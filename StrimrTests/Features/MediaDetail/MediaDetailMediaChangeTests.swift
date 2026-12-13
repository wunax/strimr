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

    @Test func `a page reads every media change since the revision it saw`() {
        let services = MediaServices.fake(server: server)
        let seenRevision = services.mediaRevision

        services.apply(.mediaDeleted(itemIDs: ["s1e1", "movie"]))
        services.apply(.mediaChanged(itemIDs: ["s1e2"]))

        #expect(services.changedMediaIDs(after: seenRevision) == ["s1e1", "movie", "s1e2"])
        #expect(services.changedMediaIDs(after: services.mediaRevision) == [])
    }

    @Test func `a page that missed forgotten changes reloads without checking`() {
        let services = MediaServices.fake(server: server)
        let seenRevision = services.mediaRevision

        for index in 0 ..< 100 {
            services.noteMediaChanged(itemID: "item-\(index)")
        }

        #expect(services.changedMediaIDs(after: seenRevision) == nil)
        #expect(services.changedMediaIDs(after: services.mediaRevision - 1) == ["item-99"])
    }
}
