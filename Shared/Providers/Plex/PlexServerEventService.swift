import Foundation

final class PlexServerEventService: MediaServerEventService {
    private weak var context: PlexAPIContext?

    init(context: PlexAPIContext) {
        self.context = context
    }

    func events() -> AsyncStream<MediaServerEvent> {
        // A server can refuse the socket of a shared or managed user while it accepts its other requests. Each retry
        // would then go through a full access recovery, so the socket gives up when it is refused again after one,
        // whether that recovery succeeded or failed for good. It tries again when the app returns to the foreground.
        var hasTriedRecovery = false
        var isRefused = false
        return ServerEventSocket.events { [weak context] in
            guard !isRefused, let context, let snapshot = try? context.serverAccessSnapshot() else { return nil }
            var settledSessions: Set<String> = []
            return ServerEventConnection(
                socket: context.session.webSocketTask(with: Self.request(snapshot: snapshot)),
                events: { data in
                    hasTriedRecovery = false
                    guard let envelope = try? JSONDecoder().decode(PlexNotificationEnvelope.self, from: data) else {
                        return []
                    }
                    return envelope.container.events(
                        ownClientIdentifier: snapshot.clientIdentifier,
                        settledSessions: &settledSessions,
                    )
                },
                onClose: { [weak context] handshakeStatus in
                    guard handshakeStatus == 401 else { return }
                    guard !hasTriedRecovery else {
                        isRefused = true
                        return
                    }
                    hasTriedRecovery = true
                    try? await context?.recoverServerAccess(afterUnauthorizedSnapshot: snapshot)
                },
            )
        }
    }

    nonisolated static func request(snapshot: PlexAPIContext.ServerAccessSnapshot) -> URLRequest {
        let url = snapshot.baseURL.appendingPathComponent(":/websockets/notifications")
        var request = URLRequest(url: ServerEventSocket.url(forServerURL: url))
        request.setValue(snapshot.authToken, forHTTPHeaderField: "X-Plex-Token")
        request.setValue(snapshot.clientIdentifier, forHTTPHeaderField: "X-Plex-Client-Identifier")
        return request
    }
}
