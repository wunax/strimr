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

    @Test func `downloads the requested part of a split version`() throws {
        let media = try media("plex-movie-multipart")
        let selected = try #require(PlexMediaServiceAdapter.partSelection(
            in: media,
            versions: media.map(PlexMediaServiceAdapter.mapFileInfoVersion),
            request: .automatic,
            partIndex: 1,
        ))

        #expect(selected.part.id == 312)
        #expect(selected.partIndex == 1)
    }

    @Test func `sends external players the part holding the resume position`() throws {
        let media = try media("plex-movie-multipart")
        let url = try PlexMediaServiceAdapter.externalPlaybackURL(
            in: media,
            version: .automatic,
            position: 3901.105,
            baseURL: #require(URL(string: "https://plex.example.com:32400")),
            token: "test-token",
        )
        let part = PlexMediaServiceAdapter.externalPlaybackPart(in: media, version: .automatic, position: 3901.105)

        #expect(url?.absoluteString ==
            "https://plex.example.com:32400/library/parts/312/1700000011/file.mp4?X-Plex-Token=test-token")
        #expect(part == ExternalPlaybackPart(offset: 3900.105, duration: 3938.315))
    }

    @Test func `sends external players a single-file version without part`() throws {
        let media = try media("plex-movie-versions")

        #expect(PlexMediaServiceAdapter.externalPlaybackPart(in: media, version: .automatic, position: 100) == nil)
    }
}
