import Foundation
@testable import Strimr
import Testing

struct PlayerViewModelReplacementTests {
    private final class Service: FakeMediaService {
        var stoppedPositions: [TimeInterval] = []
        var releaseCount = 0

        override func prepare(
            media: MediaItem,
            resume _: Bool,
            quality: TranscodeQualityPreset,
            trackPreference _: MediaTrackPreference?,
            version _: MediaVersionRequest,
            startingAt _: TimeInterval?,
        ) async throws -> PlaybackPlan {
            PlaybackPlan(
                media: media,
                url: URL(string: "https://server.test/file.mkv")!,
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
                partTimeline: nil,
            )
        }

        override func reportStarted(
            plan _: PlaybackPlan,
            position _: TimeInterval,
            isPaused _: Bool,
            currentSelection _: PlaybackStreamSelection?,
        ) async throws {}

        override func reportProgress(
            plan _: PlaybackPlan,
            position _: TimeInterval,
            isPaused _: Bool,
            currentSelection _: PlaybackStreamSelection?,
        ) async throws {}

        override func reportStopped(
            plan _: PlaybackPlan,
            position: TimeInterval,
            currentSelection _: PlaybackStreamSelection?,
        ) async throws {
            stoppedPositions.append(position)
        }

        override func release(plan _: PlaybackPlan) async {
            releaseCount += 1
        }
    }

    private let service = Service()

    @Test func `replacing a running item stops it once`() async {
        let viewModel = await loadedViewModel()
        viewModel.handlePlaybackPosition(42, isScrubbing: false)

        viewModel.stopBeforeReplacement()
        viewModel.stopBeforeReplacement()
        await settle { service.releaseCount == 1 }

        #expect(service.stoppedPositions == [42])
        #expect(service.releaseCount == 1)
    }

    @Test func `replacing a finished item sends no second stop`() async {
        let viewModel = await loadedViewModel()
        viewModel.handlePlaybackPosition(42, isScrubbing: false)
        await viewModel.markPlaybackFinished()

        viewModel.stopBeforeReplacement()
        await settle { service.stoppedPositions.count > 1 }

        #expect(service.stoppedPositions.count == 1)
    }

    @Test func `an item watched again after its end is stopped when replaced`() async {
        let viewModel = await loadedViewModel()
        await viewModel.markPlaybackFinished()
        viewModel.handlePlaybackPosition(10, isScrubbing: false)

        viewModel.stopBeforeReplacement()
        await settle { service.stoppedPositions.count == 2 }

        #expect(service.stoppedPositions.last == 10)
    }

    private func loadedViewModel() async -> PlayerViewModel {
        let server = ServerIdentity(provider: .plex, id: "server-1")
        let queue = PlaybackQueue(
            id: UUID(),
            items: [PlaybackQueueItem(
                id: UUID(), media: MediaItem.make(id: "item-1", server: server), providerQueueItemID: nil,
            )],
            currentIndex: 0,
            isShuffled: false,
        )
        let viewModel = PlayerViewModel(queue: queue, services: .fake(service, server: server))
        await viewModel.load()
        return viewModel
    }

    /// The stop is sent from a task the view model doesn't expose.
    private func settle(until condition: () -> Bool) async {
        for _ in 0 ..< 100 where !condition() {
            await Task.yield()
        }
    }
}
