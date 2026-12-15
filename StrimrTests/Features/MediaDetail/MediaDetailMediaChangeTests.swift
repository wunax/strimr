@testable import Strimr
import Testing

@MainActor
struct MediaDetailMediaChangeTests {
    private let server = ServerIdentity(provider: .jellyfin, id: "server-1")

    @Test func `series page watches the episode it offers from another season`() throws {
        let series = try #require(PlayableMediaItem(mediaItem: MediaItem.make(
            id: "series",
            server: server,
            type: .series,
        )))
        let viewModel = MediaDetailViewModel(media: series, services: .fake(server: server))
        viewModel.episodes = [MediaItem.make(id: "s1e1", server: server, type: .episode)]
        viewModel.onDeckItem = MediaItem.make(id: "s3e4", server: server, type: .episode)

        #expect(viewModel.shownMediaIDs.isSuperset(of: ["series", "s1e1", "s3e4"]))
        #expect(!viewModel.shownMediaIDs.contains("s2e1"))
    }

    @Test func `a page reads every change since the revision it saw`() {
        let services = MediaServices.fake(server: server)
        let seen = services.changeRevision

        services.apply(.mediaDeleted(itemIDs: ["s1e1", "movie"]))
        services.apply(.mediaChanged(itemIDs: ["s1e2"]))
        services.apply(.watchStateChanged(itemIDs: ["s1e3"]))

        #expect(services.changes(since: seen) == MediaChanges(media: ["s1e1", "movie", "s1e2"], watchState: ["s1e3"]))
        #expect(services.changes(since: services.changeRevision) == MediaChanges(media: [], watchState: []))
    }

    @Test func `a page that missed forgotten changes reloads without checking`() {
        let services = MediaServices.fake(server: server)
        let seen = services.changeRevision

        for index in 0 ..< 100 {
            services.noteMediaChanged(itemID: "item-\(index)")
        }

        #expect(services.changes(since: seen).media == nil)
        let previous = MediaChangeRevision(media: services.mediaRevision - 1, watchState: seen.watchState)
        #expect(services.changes(since: previous).media == ["item-99"])
    }

    @Test func `a watch state change that names no item reloads any page`() {
        let services = MediaServices.fake(server: server)
        let seen = services.changeRevision

        services.apply(.watchStateChanged(itemIDs: ["movie"]))
        services.apply(.watchStateChanged(itemIDs: []))

        #expect(services.changes(since: seen).watchState == nil)
    }

    @Test func `a media added back after its deletion is no longer deleted`() {
        let services = MediaServices.fake(server: server)

        services.apply(.mediaDeleted(itemIDs: ["movie", "other"]))
        services.apply(.mediaChanged(itemIDs: ["movie"]))

        #expect(services.deletedMediaIDs == ["other"])
    }

    @Test func `server events leave the immediate home reload to changes made from the app`() {
        let services = MediaServices.fake(server: server)

        services.apply(.mediaChanged(itemIDs: ["movie"]))
        services.apply(.watchStateChanged(itemIDs: ["movie"]))

        #expect(services.homeContentRevision == 0)
        #expect(services.serverEventRevision == ServerEventRevision(media: 1, watchState: 1))

        services.noteWatchStateChanged()
        services.noteMediaDeleted(itemID: "movie")

        #expect(services.homeContentRevision == 2)
        #expect(services.serverEventRevision == ServerEventRevision(media: 1, watchState: 1))
    }
}
