import SwiftUI

/// Applies the events of every connected server while the app is in front.
private struct ServerEventListening: ViewModifier {
    @Environment(ServerRegistry.self) private var registry
    @Environment(\.scenePhase) private var scenePhase

    private struct Key: Equatable {
        let servers: Set<ServerIdentity>
        let isActive: Bool
    }

    func body(content: Content) -> some View {
        content.task(id: Key(servers: registry.readyServers, isActive: scenePhase == .active)) {
            guard scenePhase == .active else { return }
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
