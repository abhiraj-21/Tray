import AppKit
import Foundation
import Security

/// The user's Spotify sign-in: used to list playlists and search songs. Playback itself goes through
/// AppleScript (`MusicController`), so it needs neither this sign-in nor extra permissions.
@MainActor
final class SpotifyAccount: ObservableObject {
    static let port: UInt16 = 43821
    static let redirectURI = "http://127.0.0.1:43821/callback"
    static let dashboard = URL(string: "https://developer.spotify.com/dashboard")!
    private static let scopes = "playlist-read-private playlist-read-collaborative"

    private struct Failure: LocalizedError {
        let errorDescription: String?
        init(_ text: String) { errorDescription = text }
    }

    private struct Tokens: Decodable {
        let access_token: String
        let expires_in: Double
        let refresh_token: String?
    }

    /// From the user's own app in Spotify's developer dashboard. Not a secret.
    @Published var clientID: String {
        didSet { defaults.set(clientID, forKey: "spotify.clientID") }
    }
    @Published private(set) var isConnected: Bool {
        didSet { defaults.set(isConnected, forKey: "spotify.connected") }
    }
    @Published private(set) var isConnecting = false
    @Published private(set) var error: String?
    /// While set, the Music tab shows the account screen.
    @Published var showsAccount = false

    @Published private(set) var playlists: [SpotifyPlaylist] = []
    @Published private(set) var isLoadingPlaylists = false

    @Published var query = ""
    @Published private(set) var results: [SpotifyTrack] = []
    @Published private(set) var isSearching = false
    @Published private(set) var hasSearched = false

    private let defaults = UserDefaults.standard
    private var accessToken: String?
    private var accessExpiry = Date.distantPast
    private var refreshTask: Task<String, Error>?
    private var receiver: LoopbackReceiver?
    private var searchTask: Task<Void, Never>?
    /// Bumped on disconnect so replies still in flight are ignored.
    private var generation = 0
    private var isPreview = false

    init() {
        clientID = defaults.string(forKey: "spotify.clientID") ?? ""
        isConnected = defaults.bool(forKey: "spotify.connected")
    }

    var trimmedClientID: String { clientID.trimmingCharacters(in: .whitespacesAndNewlines) }

    // MARK: Sign in / out

    func connect() {
        guard !isConnecting else { return }
        let id = trimmedClientID
        guard id.count == 32, id.allSatisfy(\.isHexDigit) else {
            error = "A Client ID is 32 letters and digits. Copy it from your app's settings."
            return
        }
        error = nil
        isConnecting = true

        let verifier = PKCE.randomString()
        let state = PKCE.randomString(bytes: 16)
        var components = URLComponents(string: "https://accounts.spotify.com/authorize")!
        components.queryItems = [
            URLQueryItem(name: "client_id", value: id),
            URLQueryItem(name: "response_type", value: "code"),
            URLQueryItem(name: "redirect_uri", value: Self.redirectURI),
            URLQueryItem(name: "scope", value: Self.scopes),
            URLQueryItem(name: "state", value: state),
            URLQueryItem(name: "code_challenge_method", value: "S256"),
            URLQueryItem(name: "code_challenge", value: PKCE.challenge(for: verifier))
        ]
        let page = components.url!
        let receiver = LoopbackReceiver()
        self.receiver = receiver
        let attempt = generation

        Task {
            do {
                let code = try await receiver.waitForCode(port: Self.port, state: state) {
                    DispatchQueue.main.async { _ = NSWorkspace.shared.open(page) }
                }
                let tokens = try await requestTokens(["grant_type": "authorization_code",
                                                      "code": code,
                                                      "redirect_uri": Self.redirectURI,
                                                      "client_id": id,
                                                      "code_verifier": verifier])
                guard attempt == generation else { return }
                guard let refresh = tokens.refresh_token, await Keychain.save(refresh) else {
                    throw Failure("Couldn't save the sign-in to your keychain.")
                }
                remember(tokens)
                isConnected = true
                isConnecting = false
                AppModel.shared.postNudge(Nudge(title: "Spotify connected",
                                                message: "Search and playlists are ready.",
                                                symbol: "checkmark.circle.fill",
                                                tint: .green))
                showsAccount = false
                loadPlaylists()
            } catch {
                guard attempt == generation else { return }
                isConnecting = false
                self.error = error.localizedDescription
            }
        }
    }

    func cancelConnect() {
        receiver?.cancel()
    }

    func disconnect() {
        generation += 1
        receiver?.cancel()
        refreshTask?.cancel()
        refreshTask = nil
        searchTask?.cancel()
        accessToken = nil
        isConnected = false
        isConnecting = false
        isSearching = false
        isLoadingPlaylists = false
        hasSearched = false
        playlists = []
        results = []
        query = ""
        error = nil
        Task { await Keychain.delete() }
    }

    // MARK: Playlists and search

    func loadPlaylists() {
        guard !isPreview, isConnected, !isLoadingPlaylists else { return }
        isLoadingPlaylists = true
        let attempt = generation
        Task {
            do {
                var found: [SpotifyPlaylist] = []
                for offset in stride(from: 0, to: 500, by: 50) {
                    let data = try await get("me/playlists", ["limit": "50", "offset": "\(offset)"])
                    let page = try SpotifyResponse.playlists(from: data)
                    found += page.items
                    if !page.hasMore { break }
                }
                guard attempt == generation else { return }
                playlists = found
                error = nil
            } catch {
                guard attempt == generation else { return }
                self.error = error.localizedDescription
            }
            isLoadingPlaylists = false
        }
    }

    /// Debounced song search.
    func scheduleSearch() {
        searchTask?.cancel()
        let text = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !isPreview else { return }
        guard !text.isEmpty, isConnected else {
            results = []
            hasSearched = false
            isSearching = false
            return
        }
        searchTask = Task {
            try? await Task.sleep(nanoseconds: 350_000_000)
            guard !Task.isCancelled else { return }
            isSearching = true
            do {
                // Spotify caps personal apps at 10 results per request.
                let data = try await get("search", ["q": text, "type": "track", "limit": "10"])
                let tracks = try SpotifyResponse.tracks(from: data)
                guard !Task.isCancelled else { return }
                results = tracks
                error = nil
            } catch {
                guard !Task.isCancelled else { return }
                results = []
                self.error = error.localizedDescription
            }
            isSearching = false
            hasSearched = true
        }
    }

    // MARK: Requests

    private func get(_ path: String, _ query: [String: String], retrying: Bool = true) async throws -> Data {
        var components = URLComponents(string: "https://api.spotify.com/v1/\(path)")!
        components.queryItems = query.map { URLQueryItem(name: $0.key, value: $0.value) }
        var request = URLRequest(url: components.url!)
        request.setValue("Bearer \(try await token())", forHTTPHeaderField: "Authorization")
        let (data, response) = try await URLSession.shared.data(for: request)
        switch (response as? HTTPURLResponse)?.statusCode ?? 0 {
        case 200:
            return data
        case 401 where retrying:
            accessToken = nil
            return try await get(path, query, retrying: false)
        case 403:
            throw Failure("Spotify refused. The app owner needs Premium, and your account must be added to the app's users.")
        case 429:
            throw Failure("Spotify is limiting requests. Try again in a moment.")
        case let status:
            throw Failure("Spotify request failed (\(status)).")
        }
    }

    /// A valid access token, refreshing it when needed. Concurrent callers share one refresh.
    private func token() async throws -> String {
        if let accessToken, accessExpiry > Date().addingTimeInterval(60) { return accessToken }
        if let refreshTask { return try await refreshTask.value }
        let task = Task { () throws -> String in
            guard let refresh = await Keychain.load() else {
                throw Failure("Couldn't read the Spotify sign-in from your keychain.")
            }
            let attempt = generation
            let tokens = try await requestTokens(["grant_type": "refresh_token",
                                                  "refresh_token": refresh,
                                                  "client_id": trimmedClientID])
            guard attempt == generation else { throw CancellationError() }
            if let replacement = tokens.refresh_token { _ = await Keychain.save(replacement) }
            remember(tokens)
            return tokens.access_token
        }
        refreshTask = task
        defer { refreshTask = nil }
        return try await task.value
    }

    private func remember(_ tokens: Tokens) {
        accessToken = tokens.access_token
        accessExpiry = Date().addingTimeInterval(tokens.expires_in)
    }

    private func requestTokens(_ form: [String: String]) async throws -> Tokens {
        var request = URLRequest(url: URL(string: "https://accounts.spotify.com/api/token")!)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~")
        request.httpBody = Data(form.map { key, value in
            "\(key)=\(value.addingPercentEncoding(withAllowedCharacters: allowed) ?? "")"
        }.joined(separator: "&").utf8)

        let (data, response) = try await URLSession.shared.data(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else {
            // Sign-ins expire (after about six months) or can be revoked from the Spotify account page.
            if form["grant_type"] == "refresh_token", String(decoding: data, as: UTF8.self).contains("invalid_grant") {
                disconnect()
                let expired = Failure("Your Spotify sign-in expired. Connect again.")
                error = expired.errorDescription
                throw expired
            }
            throw Failure("Spotify sign-in failed. Check the Client ID and Redirect URI.")
        }
        return try JSONDecoder().decode(Tokens.self, from: data)
    }

    /// Developer aid for `--snapshot`: shows sample data without touching the network or keychain.
    func setPreview(playlists sample: [SpotifyPlaylist], results tracks: [SpotifyTrack], connected: Bool) {
        isPreview = true
        // Assigning here would overwrite the saved flag, so put it back afterwards.
        let saved = defaults.object(forKey: "spotify.connected")
        isConnected = connected
        defaults.set(saved, forKey: "spotify.connected")
        playlists = sample
        results = tracks
        hasSearched = !tracks.isEmpty
    }
}

/// The long-lived refresh token, kept in the login keychain. Calls run off the main thread because
/// macOS may stop to ask the user before handing the item over.
private enum Keychain {
    private static var query: [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: "com.tray.notch.spotify",
         kSecAttrAccount as String: "refresh-token"]
    }

    static func save(_ value: String) async -> Bool {
        await Task.detached {
            let data = [kSecValueData as String: Data(value.utf8)]
            var status = SecItemUpdate(query as CFDictionary, data as CFDictionary)
            if status == errSecItemNotFound {
                status = SecItemAdd(query.merging(data) { $1 } as CFDictionary, nil)
            }
            return status == errSecSuccess
        }.value
    }

    static func load() async -> String? {
        await Task.detached {
            var request = query
            request[kSecReturnData as String] = true
            var found: CFTypeRef?
            guard SecItemCopyMatching(request as CFDictionary, &found) == errSecSuccess,
                  let data = found as? Data else { return nil }
            return String(data: data, encoding: .utf8)
        }.value
    }

    static func delete() async {
        await Task.detached { _ = SecItemDelete(query as CFDictionary) }.value
    }
}
