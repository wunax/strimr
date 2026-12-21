import SwiftUI

/// Applies the events of every connected server until the app goes to the background.
private struct ServerEventListening: ViewModifier {
    @Environment(ServerRegistry.self) private var registry
    @Environment(\.scenePhase) private var scenePhase

    private struct Key: Equatable {
        let services: [ObjectIdentifier]
        let servers: Set<ServerIdentity>
        let isInBackground: Bool
    }

    func body(content: Content) -> some View {
        // An inactive scene keeps listening: a Mac window that is not in front is still visible.
        content.task(id: Key(
            services: registry.connectedServices.map(ObjectIdentifier.init),
            servers: registry.readyServers,
            isInBackground: scenePhase == .background,
        )) {
            guard scenePhase != .background else { return }
            let ready = registry.readyServers
            await withTaskGroup(of: Void.self) { group in
                for services in registry.connectedServices where ready.contains(services.identity) {
                    guard let source = services.serverEvents else { continue }
                    group.addTask { @MainActor in
                        for await event in source.events() {
                            services.apply(event)
                        }
                    }
                }
            }
        }
    }
}

extension View {
    func listensToServerEvents() -> some View {
        modifier(ServerEventListening())
    }
}
