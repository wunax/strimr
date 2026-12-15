import Foundation
import OSLog

/// One connection of a `ServerEventSocket`.
struct ServerEventConnection {
    let socket: URLSessionWebSocketTask
    /// Text sent at every keep-alive interval, for servers that close a socket without it. A ping when nil.
    var keepAliveMessage: String?
    /// Events of one message. Messages arrive in order, so the closure can keep state for the connection.
    let events: (Data) -> [MediaServerEvent]
    /// Called once the connection is lost, with the status of a refused handshake.
    var onClose: (_ handshakeStatus: Int?) async -> Void = { _ in }
}

/// Keeps a websocket of a media server open and maps its messages to events.
enum ServerEventSocket {
    private static let logger = Logger(subsystem: "Strimr", category: "ServerEvents")
    private static let initialRetryDelay: Duration = .seconds(1)
    private static let maximumRetryDelay: Duration = .seconds(60)
    /// Below the 60 s idle timeout of `URLSession`, which otherwise closes a quiet socket.
    private static let keepAliveInterval: Duration = .seconds(30)

    /// - Parameter connect: Opens a connection, also after a lost one. Returning nil ends the stream.
    static func events(connect: @escaping () -> ServerEventConnection?) -> AsyncStream<MediaServerEvent> {
        AsyncStream { continuation in
            let task = Task {
                await run(connect: connect, continuation: continuation)
                continuation.finish()
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    nonisolated static func url(forServerURL url: URL) -> URL {
        var components = URLComponents(url: url, resolvingAgainstBaseURL: false)
        components?.scheme = url.scheme == "http" ? "ws" : "wss"
        return components?.url ?? url
    }

    private static func run(
        connect: () -> ServerEventConnection?,
        continuation: AsyncStream<MediaServerEvent>.Continuation,
    ) async {
        var retryDelay = initialRetryDelay
        while !Task.isCancelled {
            guard let connection = connect() else { return }
            do {
                try await listen(on: connection) { events in
                    retryDelay = initialRetryDelay
                    for event in events {
                        continuation.yield(event)
                    }
                }
            } catch {
                guard !Task.isCancelled else { return }
                let handshakeStatus = (connection.socket.response as? HTTPURLResponse)?.statusCode
                logger.debug(
                    "Socket closed with status \(handshakeStatus ?? 0): \(error.localizedDescription, privacy: .public)",
                )
                await connection.onClose(handshakeStatus)
            }
            do {
                try await Task.sleep(for: retryDelay)
            } catch {
                return
            }
            retryDelay = min(retryDelay * 2, maximumRetryDelay)
        }
    }

    private static func listen(
        on connection: ServerEventConnection,
        receive: ([MediaServerEvent]) -> Void,
    ) async throws {
        let socket = connection.socket
        socket.resume()
        let keepAlive = Task {
            while !Task.isCancelled {
                try await Task.sleep(for: keepAliveInterval)
                if let message = connection.keepAliveMessage {
                    try await socket.send(.string(message))
                } else {
                    socket.sendPing { error in
                        if error != nil {
                            socket.cancel(with: .abnormalClosure, reason: nil)
                        }
                    }
                }
            }
        }
        defer {
            keepAlive.cancel()
            socket.cancel(with: .goingAway, reason: nil)
        }
        try await withTaskCancellationHandler {
            while true {
                let data: Data = switch try await socket.receive() {
                case let .string(text): Data(text.utf8)
                case let .data(data): data
                @unknown default: Data()
                }
                receive(connection.events(data))
            }
        } onCancel: {
            socket.cancel(with: .goingAway, reason: nil)
        }
    }
}
