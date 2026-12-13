import Foundation

final class PlexServerEventService: MediaServerEventService {
    private weak var context: PlexAPIContext?

    init(context: PlexAPIContext) {
        self.context = context
    }

    func events() -> AsyncStream<MediaServerEvent> {
        ServerEventSocket.events { [weak context] in
            guard let context, let snapshot = try? context.serverAccessSnapshot() else { return nil }
            var settledSessions: Set<String> = []
            return ServerEventConnection(
                socket: context.session.webSocketTask(with: Self.request(snapshot: snapshot)),
                events: { data in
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
