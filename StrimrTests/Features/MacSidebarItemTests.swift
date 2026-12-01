#if os(macOS)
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
    }
#endif
