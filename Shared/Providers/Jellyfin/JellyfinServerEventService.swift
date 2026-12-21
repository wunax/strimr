import Foundation

final class JellyfinServerEventService: MediaServerEventService {
    private weak var context: JellyfinAPIContext?

    init(context: JellyfinAPIContext) {
        self.context = context
    }

    func events() -> AsyncStream<MediaServerEvent> {
        ServerEventSocket.events { [weak context] in
            guard let socket = context?.eventSocket() else { return nil }
            return ServerEventConnection(
                socket: socket,
                keepAliveMessage: JellyfinSocketMessage.keepAlive,
                events: { data in
                    (try? JSONDecoder().decode(JellyfinSocketMessage.self, from: data))?.events ?? []
                },
            )
        }
    }
}
