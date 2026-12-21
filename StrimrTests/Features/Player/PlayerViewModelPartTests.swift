import Foundation
@testable import Strimr
import Testing

struct PlayerViewModelPartTests {
    private final class Service: FakeMediaService {
        var serverViewOffset: TimeInterval = 4000
        var startPositions: [TimeInterval?] = []
        var releasedURLs: [URL] = []

        override func prepare(
            media: MediaItem,
            resume _: Bool,
            quality: TranscodeQualityPreset,
            trackPreference _: MediaTrackPreference?,
            version _: MediaVersionRequest,
            startingAt position: TimeInterval?,
        ) async throws -> PlaybackPlan {
            startPositions.append(position)
            let timeline = PlaybackPartTimeline(durations: [("1", 3600), ("2", 3600)], currentIndex: 0)?
                .opening(position.map { $0 < 3600 ? 0 : 1 } ?? 1)
            return PlaybackPlan(
                media: MediaItem.make(id: media.id, server: media.identity.server, viewOffset: serverViewOffset),
                url: URL(string: "https://server.test/part-\(startPositions.count).mkv")!,
                httpHeaders: [:],
                method: .directPlay,
                requestedQuality: quality,
                effectiveQuality: quality,
                qualityFallbackMessage: nil,
                mediaSourceID: nil,
                playSessionID: nil,
                transcodeSessionID: nil,
                initialPosition: nil,
                selectedAudioIndex: nil,
                selectedSubtitleIndex: nil,
                subtitleSelectionIsOff: false,
                tracks: [],
                externalSubtitles: [],
                chapters: [],
                skipSegments: [],
                scrubThumbnailSource: nil,
                versions: [],
                versionID: nil,
                partTimeline: timeline,
            )
        }

        override func release(plan: PlaybackPlan) async {
            releasedURLs.append(plan.url)
        }

        override func reportStopped(
            plan _: PlaybackPlan,
            position _: TimeInterval,
            currentSelection _: PlaybackStreamSelection?,
        ) async throws {}
    }

    private func viewModel(_ service: Service, itemViewOffset: TimeInterval?) -> PlayerViewModel {
        let server = ServerIdentity(provider: .plex, id: "server-1")
        let media = MediaItem.make(id: "item-1", server: server, viewOffset: itemViewOffset)
        let queue = PlaybackQueue(
            id: UUID(),
            items: [PlaybackQueueItem(id: UUID(), media: media, providerQueueItemID: nil)],
            currentIndex: 0,
            isShuffled: false,
        )
        return PlayerViewModel(queue: queue, services: .fake(service, server: server))
    }

    @Test func `resuming lets the server's fresh position pick the file`() async {
        let service = Service()
        let viewModel = viewModel(service, itemViewOffset: 600)

        await viewModel.load()

        #expect(service.startPositions == [nil])
        #expect(viewModel.resumePosition == 4000)
        #expect(viewModel.partTimeline?.covers(4000) == true)
    }

    @Test func `a part prepared after the player closed is released and never loaded`() async throws {
        let service = Service()
        let viewModel = viewModel(service, itemViewOffset: 600)
        await viewModel.load()
        let firstURL = viewModel.playbackURL

        viewModel.handleStop()
        let result = try await viewModel.openPart(containing: 100)

        #expect(result == nil)
        #expect(viewModel.playbackURL == firstURL)
        #expect(try service.releasedURLs == [#require(URL(string: "https://server.test/part-2.mkv"))])
    }
}
