import Foundation
@testable import Strimr
import Testing

struct PlexMultipartPlaybackTests {
    private func media(_ fixture: String) throws -> [PlexMedia] {
        let container = try Fixtures.decode(PlexItemMediaContainer.self, from: fixture)
        return try #require(container.mediaContainer.metadata?.first?.media)
    }

    private func selection(
        _ fixture: String,
        position: TimeInterval?,
    ) throws -> PlexMediaServiceAdapter.VersionSelection {
        let media = try media(fixture)
        return try #require(PlexMediaServiceAdapter.selection(
            in: media,
            versions: media.map(PlexMediaServiceAdapter.mapFileInfoVersion),
            request: .automatic,
            position: position,
        ))
    }

    @Test func `places the parts of a split version on one timeline`() throws {
        let timeline = try #require(PlexMediaServiceAdapter.partTimeline(for: media("plex-movie-multipart")[0]))

        #expect(timeline.spans.map(\.partID) == ["311", "312"])
        #expect(abs(timeline.duration - 7838.42) < 0.0001)
    }

    @Test func `opens the first part from the start`() throws {
        let selected = try selection("plex-movie-multipart", position: nil)

        #expect(selected.partIndex == 0)
        #expect(selected.part.id == 311)
        #expect(selected.partTimeline?.currentIndex == 0)
    }

    @Test func `opens the part holding the resume position`() throws {
        let selected = try selection("plex-movie-multipart", position: 3901.105)

        #expect(selected.partIndex == 1)
        #expect(selected.part.key == "/library/parts/312/1700000011/file.mp4")
        #expect(selected.part.stream?.map(\.id) == [413, 414])
        #expect(selected.partTimeline?.currentIndex == 1)
    }

    @Test func `opens the next part for a position in the last second of a part`() throws {
        #expect(try selection("plex-movie-multipart", position: 3899.6).partIndex == 1)
        #expect(try selection("plex-movie-multipart", position: 1800).partIndex == 0)
    }

    @Test func `keeps a single-file version on its own file`() throws {
        let selected = try selection("plex-movie-versions", position: 3901)

        #expect(selected.partIndex == 0)
        #expect(selected.partTimeline == nil)
    }
}
