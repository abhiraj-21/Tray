import Foundation
import Network

/// A one-shot web server on 127.0.0.1 that catches the browser redirect at the end of sign-in.
/// All mutable state is confined to `queue`.
final class LoopbackReceiver: @unchecked Sendable {
    enum Failure: LocalizedError {
        case denied, timedOut, cancelled, portBusy

        var errorDescription: String? {
            switch self {
            case .denied: return "Spotify sign-in was declined."
            case .timedOut: return "Sign-in timed out. Try again."
            case .cancelled: return "Sign-in cancelled."
            case .portBusy: return "Couldn't listen for the sign-in reply. Is another copy of Tray running?"
            }
        }
    }

    private let queue = DispatchQueue(label: "tray.spotify.loopback")
    private var listener: NWListener?
    private var continuation: CheckedContinuation<String, Error>?

    /// Waits for `/callback?code=…&state=…` and returns the code. `ready` runs once the server listens.
    func waitForCode(port: UInt16, state: String, timeout: TimeInterval = 180,
                     ready: @escaping @Sendable () -> Void) async throws -> String {
        try await withCheckedThrowingContinuation { continuation in
            queue.async {
                self.continuation = continuation
                do {
                    let parameters = NWParameters.tcp
                    parameters.allowLocalEndpointReuse = true
                    // Loopback only: nothing else on the network can reach this server.
                    parameters.requiredLocalEndpoint = .hostPort(host: "127.0.0.1",
                                                                 port: NWEndpoint.Port(rawValue: port)!)
                    let listener = try NWListener(using: parameters)
                    self.listener = listener
                    listener.stateUpdateHandler = { update in
                        switch update {
                        case .ready: ready()
                        case .failed: self.finish(.failure(Failure.portBusy))
                        default: break
                        }
                    }
                    listener.newConnectionHandler = { connection in
                        self.serve(connection, state: state)
                    }
                    listener.start(queue: self.queue)
                    self.queue.asyncAfter(deadline: .now() + timeout) { [weak listener] in
                        guard let listener, self.listener === listener else { return }
                        self.finish(.failure(Failure.timedOut))
                    }
                } catch {
                    self.finish(.failure(Failure.portBusy))
                }
            }
        }
    }

    func cancel() {
        queue.async { self.finish(.failure(Failure.cancelled)) }
    }

    private func serve(_ connection: NWConnection, state: String) {
        connection.start(queue: queue)
        connection.receive(minimumIncompleteLength: 1, maximumLength: 16384) { data, _, _, _ in
            let request = data.map { String(decoding: $0, as: UTF8.self) } ?? ""
            guard let reply = Self.reply(to: request, state: state) else {
                Self.respond(connection, status: "404 Not Found", message: "Nothing here.") {}
                return
            }
            let message: String
            switch reply {
            case .success: message = "Tray is connected to Spotify. You can close this tab."
            case .failure: message = "Tray was not connected. You can close this tab."
            }
            Self.respond(connection, status: "200 OK", message: message) { self.finish(reply) }
        }
    }

    /// The outcome carried by a request line, or `nil` if it isn't our callback (wrong path or state).
    static func reply(to request: String, state: String) -> Result<String, Error>? {
        let words = request.prefix { $0 != "\r" && $0 != "\n" }.split(separator: " ")
        guard words.count >= 2, words[0] == "GET",
              let components = URLComponents(string: "http://127.0.0.1" + words[1]),
              components.path == "/callback" else { return nil }
        let items = components.queryItems ?? []
        func value(_ name: String) -> String? { items.first { $0.name == name }?.value }
        guard value("state") == state else { return nil }
        if let code = value("code"), !code.isEmpty { return .success(code) }
        return .failure(Failure.denied)
    }

    private static func respond(_ connection: NWConnection, status: String, message: String,
                                then: @escaping @Sendable () -> Void) {
        let body = "<!doctype html><meta charset=\"utf-8\"><title>Tray</title>"
            + "<body style=\"font:16px -apple-system;margin:4em;text-align:center\">\(message)</body>"
        let response = "HTTP/1.1 \(status)\r\nContent-Type: text/html; charset=utf-8\r\n"
            + "Content-Length: \(body.utf8.count)\r\nConnection: close\r\n\r\n\(body)"
        connection.send(content: Data(response.utf8), isComplete: true, completion: .contentProcessed { _ in
            connection.cancel()
            then()
        })
    }

    private func finish(_ result: Result<String, Error>) {
        listener?.cancel()
        listener = nil
        continuation?.resume(with: result)
        continuation = nil
    }
}
