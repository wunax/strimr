import Foundation
import OSLog

final class PlexServerEventService: MediaServerEventService {
    private static let logger = Logger(subsystem: "Strimr", category: "PlexServerEvents")
    private static let initialRetryDelay: Duration = .seconds(1)
    private static let maximumRetryDelay: Duration = .seconds(60)
    /// Below the 60 s idle timeout of `URLSession`, which otherwise closes a quiet socket.
    private static let pingInterval: Duration = .seconds(30)

    private weak var context: PlexAPIContext?

    init(context: PlexAPIContext) {
        self.context = context
    }

    func events() -> AsyncStream<MediaServerEvent> {
        AsyncStream { continuation in
            let task = Task { [weak self] in
                await self?.run(continuation: continuation)
                continuation.finish()
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    private func run(continuation: AsyncStream<MediaServerEvent>.Continuation) async {
        var retryDelay = Self.initialRetryDelay
        while !Task.isCancelled {
            guard let context, let snapshot = try? context.serverAccessSnapshot() else { return }
            let socket = context.session.webSocketTask(with: Self.request(snapshot: snapshot))
            do {
                try await listen(on: socket, ownClientIdentifier: snapshot.clientIdentifier) { events in
                    retryDelay = Self.initialRetryDelay
                    for event in events {
                        continuation.yield(event)
                    }
                }
            } catch {
                guard !Task.isCancelled else { return }
                Self.logger.debug("Socket closed: \(error.localizedDescription, privacy: .public)")
                if (socket.response as? HTTPURLResponse)?.statusCode == 401 {
                    try? await context.recoverServerAccess(afterUnauthorizedSnapshot: snapshot)
                }
            }
            do {
                try await Task.sleep(for: retryDelay)
            } catch {
                return
            }
            retryDelay = min(retryDelay * 2, Self.maximumRetryDelay)
        }
    }

    private func listen(
        on socket: URLSessionWebSocketTask,
        ownClientIdentifier: String,
        receive: ([MediaServerEvent]) -> Void,
    ) async throws {
        socket.resume()
        let pings = Task {
            while !Task.isCancelled {
                try await Task.sleep(for: Self.pingInterval)
                socket.sendPing { error in
                    if error != nil {
                        socket.cancel(with: .abnormalClosure, reason: nil)
                    }
                }
            }
        }
        var settledSessions: Set<String> = []
        defer {
            pings.cancel()
            socket.cancel(with: .goingAway, reason: nil)
        }
        try await withTaskCancellationHandler {
            while true {
                let message = try await socket.receive()
                guard let container = Self.decode(message) else { continue }
                receive(container.events(
                    ownClientIdentifier: ownClientIdentifier,
                    settledSessions: &settledSessions,
                ))
            }
        } onCancel: {
            socket.cancel(with: .goingAway, reason: nil)
        }
    }

    private nonisolated static func decode(_ message: URLSessionWebSocketTask.Message) -> PlexNotificationContainer? {
        let data: Data = switch message {
        case let .string(text): Data(text.utf8)
        case let .data(data): data
        @unknown default: Data()
        }
        return try? JSONDecoder().decode(PlexNotificationEnvelope.self, from: data).container
    }

    nonisolated static func request(snapshot: PlexAPIContext.ServerAccessSnapshot) -> URLRequest {
        let url = snapshot.baseURL.appendingPathComponent(":/websockets/notifications")
        var components = URLComponents(url: url, resolvingAgainstBaseURL: false)
        components?.scheme = snapshot.baseURL.scheme == "http" ? "ws" : "wss"
        var request = URLRequest(url: components?.url ?? url)
        request.setValue(snapshot.authToken, forHTTPHeaderField: "X-Plex-Token")
        request.setValue(snapshot.clientIdentifier, forHTTPHeaderField: "X-Plex-Client-Identifier")
        return request
    }
}
