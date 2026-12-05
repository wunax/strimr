#if os(macOS)
    import Foundation
    @testable import Strimr
    import Testing

    struct MacSidebarItemTests {
        @Test func `downloads and the Plex server dashboard are hidden from a child profile`() {
            #expect(AppModel.SidebarItem.downloads.isHiddenForChildProfiles)
            #expect(AppModel.SidebarItem.plexServer.isHiddenForChildProfiles)
        }

        @Test func `browsing items stay available to a child profile`() {
            let items: [AppModel.SidebarItem] = [
                .home, .search, .libraries, .favorites, .liveTV, .settings,
                .library(LibraryIdentity(server: ServerIdentity(provider: .plex, id: "server"), libraryID: "1")),
            ]

            #expect(items.allSatisfy { !$0.isHiddenForChildProfiles })
        }

        @MainActor
        @Test func `a child profile leaves the Plex server dashboard for Home`() {
            let model = AppModel(settingsManager: SettingsManager(userDefaults: TestDefaults.make()))
            model.selection = .plexServer

            model.leaveItemHiddenForChild(isChildProfileActive: false)
            #expect(model.selection == .plexServer)

            model.leaveItemHiddenForChild(isChildProfileActive: true)
            #expect(model.selection == .home)
        }

        @MainActor
        @Test func `a child profile keeps a browsing selection`() {
            let model = AppModel(settingsManager: SettingsManager(userDefaults: TestDefaults.make()))
            model.selection = .favorites

            model.leaveItemHiddenForChild(isChildProfileActive: true)

            #expect(model.selection == .favorites)
        }
    }
#endif
