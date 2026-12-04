import CryptoKit
import Foundation

/// A playlist Tray can start in Spotify.
struct SpotifyPlaylist: Identifiable, Codable, Equatable {
    var name: String
    let uri: String
    var id: String { uri }
}

struct SpotifyTrack: Identifiable, Equatable {
    let uri: String
    let title: String
    let artist: String
    let album: String
    /// Playing inside the album lets the music continue after the chosen song.
    let albumURI: String?
    var id: String { uri }
}

/// Turns what a user copies from Spotify into a URI that is safe to hand to AppleScript.
enum SpotifyLink {
    private static let kinds: Set<String> = ["playlist", "album"]

    /// Accepts `https://open.spotify.com/playlist/<id>?si=…` (also with an `intl-xx` prefix) and
    /// `spotify:playlist:<id>`, for playlists and albums. Anything else returns `nil`.
    static func uri(from text: String) -> String? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let parts: [String]
        if trimmed.hasPrefix("spotify:") {
            parts = Array(trimmed.components(separatedBy: ":").dropFirst())
        } else {
            guard let url = URL(string: trimmed), url.scheme == "https",
                  url.host == "open.spotify.com" else { return nil }
            parts = url.pathComponents.filter { $0 != "/" && !$0.hasPrefix("intl-") }
        }
        guard parts.count == 2, kinds.contains(parts[0]), isID(parts[1]) else { return nil }
        return "spotify:\(parts[0]):\(parts[1])"
    }

    /// Whether `uri` has the `spotify:<kind>:<base62 id>` shape.
    static func isSafe(_ uri: String) -> Bool {
        let parts = uri.components(separatedBy: ":")
        return parts.count == 3 && parts[0] == "spotify"
            && ["playlist", "album", "track"].contains(parts[1]) && isID(parts[2])
    }

    private static func isID(_ text: String) -> Bool {
        !text.isEmpty && text.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber) }
    }
}

/// OAuth "Authorization Code with PKCE", which needs no client secret.
enum PKCE {
    static func randomString(bytes count: Int = 48) -> String {
        var generator = SystemRandomNumberGenerator()
        let bytes = (0..<count).map { _ in UInt8.random(in: .min ... .max, using: &generator) }
        return base64URL(Data(bytes))
    }

    static func challenge(for verifier: String) -> String {
        base64URL(Data(SHA256.hash(data: Data(verifier.utf8))))
    }

    private static func base64URL(_ data: Data) -> String {
        data.base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }
}

/// The parts of Spotify's Web API responses that Tray reads.
enum SpotifyResponse {
    private struct PlaylistPage: Decodable {
        struct Entry: Decodable { let name: String?; let uri: String? }
        let items: [Entry?]
        let next: String?
    }

    private struct SearchPage: Decodable {
        struct Named: Decodable { let name: String? }
        struct Album: Decodable { let name: String?; let uri: String? }
        struct Track: Decodable { let name: String?; let uri: String?; let artists: [Named]?; let album: Album? }
        struct Tracks: Decodable { let items: [Track?] }
        let tracks: Tracks
    }

    static func playlists(from data: Data) throws -> (items: [SpotifyPlaylist], hasMore: Bool) {
        let page = try JSONDecoder().decode(PlaylistPage.self, from: data)
        let items = page.items.compactMap { entry -> SpotifyPlaylist? in
            guard let uri = entry?.uri, SpotifyLink.isSafe(uri) else { return nil }
            let name = entry?.name ?? ""
            return SpotifyPlaylist(name: name.isEmpty ? "Untitled playlist" : name, uri: uri)
        }
        return (items, page.next != nil)
    }

    static func tracks(from data: Data) throws -> [SpotifyTrack] {
        try JSONDecoder().decode(SearchPage.self, from: data).tracks.items.compactMap { track in
            guard let track, let uri = track.uri, SpotifyLink.isSafe(uri) else { return nil }
            return SpotifyTrack(uri: uri,
                                title: track.name ?? "Untitled",
                                artist: (track.artists ?? []).compactMap(\.name).joined(separator: ", "),
                                album: track.album?.name ?? "",
                                albumURI: track.album?.uri.flatMap { SpotifyLink.isSafe($0) ? $0 : nil })
        }
    }
}
