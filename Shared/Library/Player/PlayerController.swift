import AetherEngine
import AVFoundation
import Combine
import CoreGraphics
import Foundation
import Observation
import SwiftAssRenderer
import SwiftUI

struct PlayerScrubPreview {
    var position: Double
    var image: CGImage?
}

@MainActor
@Observable
final class PlayerController {
    fileprivate let engine: AetherEngine

    var isPaused = false
    var isBuffering = false
    var duration: Double?
    var position = 0.0
    var sourcePosition = 0.0
    var bufferedAhead = 0.0
    var isLive = false
    var liveEdgeTime = 0.0
    var behindLiveSeconds = 0.0
    var isAtLiveEdge = true
    var seekableLiveRange: ClosedRange<Double>?
    var sourceVideoSize: CGSize?
    private(set) var displayVideoSize: CGSize?
    private(set) var videoZoom = VideoZoom.fit
    @ObservationIgnored private var videoZoomContext: String?
    var videoFormatBadge: PlayerVideoFormatBadge?
    var subtitleCues: [SubtitleCue] = []
    var subtitleMaxCueDuration = 60.0
    var assRenderer: AssSubtitlesRenderer?
    var activeSubtitleCodec: String?
    var errorMessage: String?
    #if os(iOS) || os(macOS)
        var showsPictureInPictureControl = false
        var isPictureInPictureAvailable = false
        var isPictureInPictureActive = false
        var isPictureInPictureTransitioning = false
        @ObservationIgnored var onPictureInPictureStartFailed: (() -> Void)?
        @ObservationIgnored var onPictureInPictureRestoreRequested: (() -> Void)?
    #endif
    private(set) var scrubPreview: PlayerScrubPreview?
    private(set) var audioDelayMilliseconds = 0
    private(set) var subtitleDelayMilliseconds = 0
    private(set) var isApplyingAudioDelay = false
    private(set) var audioShaping = AudioShaping()
    private(set) var audioShapingState: AudioShapingState = .off
    private(set) var videoRoute: VideoRoute = .none
    private(set) var selectedSubtitleTrackID: Int?
    private(set) var volume: Float = 1.0
    private(set) var isCoordinatedPlayback = false
    private(set) var speedBoost = SpeedBoost()
    /// Set for a version split across files: `position`, `duration` and seeks are in item time, the engine plays the
    /// open part in its own time.
    private(set) var partTimeline: PlaybackPartTimeline?

    func setVideoZoom(_ zoom: VideoZoom) {
        videoZoom = zoom
    }

    func prepareVideoZoom(for context: String?, persistedMode: PlayerVideoScaleMode) {
        videoZoom = VideoZoom.carriedOver(
            videoZoom,
            from: videoZoomContext,
            to: context,
            persistedMode: persistedMode,
        )
        videoZoomContext = context
    }

    var isMuted: Bool {
        volume == 0
    }

    /// Where subtitles are drawn from: the source time moved by the subtitle delay.
    var subtitlePosition: Double {
        sourcePosition - Double(subtitleDelayMilliseconds) / 1000
    }

    var audioDelayAvailability: PlaybackOffsetAvailability {
        .audio(
            isNativeBypass: videoRoute == .remoteBypass,
            isAudioOnly: videoRoute == .audio,
            isLiveWithoutDVR: isLive && !hasLiveDVRWindow && seekableLiveRange == nil,
        )
    }

    /// AVPlayer owns the audio on the native bypass, so the engine has no PCM to shape there.
    var isAudioShapingAvailable: Bool {
        videoRoute != .remoteBypass && audioShapingState != .unavailable
    }

    func subtitleDelayAvailability(burnsSubtitles: Bool) -> PlaybackOffsetAvailability {
        .subtitles(
            isNativeBypass: videoRoute == .remoteBypass,
            burnsSubtitles: burnsSubtitles,
            hasActiveSubtitleTrack: selectedSubtitleTrackID != nil,
        )
    }

    @ObservationIgnored var onMediaLoaded: (() -> Void)?
    /// The engine could not demux a live stream it read itself; the server-transcoded route may still play it.
    @ObservationIgnored var onLiveDemuxFailure: ((Error) -> Void)?
    @ObservationIgnored var onPlaybackEnded: (() -> Void)?
    /// Asks for the file holding the item time: the end of a part, or a seek outside the open one.
    @ObservationIgnored var onPartChangeRequested: ((Double) -> Void)?

    @ObservationIgnored private var cancellables: Set<AnyCancellable> = []
    @ObservationIgnored private var coordinatedPlaybackIdentifier: String?
    @ObservationIgnored private var hasStartedPlayback = false
    @ObservationIgnored private var isStopping = false
    @ObservationIgnored private var playbackRate: Float = 1.0
    @ObservationIgnored private var styledASSSubtitles = true
    @ObservationIgnored private var mediaIdentifier = "media"
    @ObservationIgnored private var hasLiveDVRWindow = false
    @ObservationIgnored private var audioDelayDispatch = AudioDelayDispatch()
    @ObservationIgnored private var audioDelayDispatchTask: Task<Void, Never>?
    @ObservationIgnored private var audioDelayApplyPhase = AudioDelayApplyPhase.idle
    @ObservationIgnored private var audioDelayApplyTimeoutTask: Task<Void, Never>?
    @ObservationIgnored private var providerStreamIDsByFFIndex: [Int: Int] = [:]
    @ObservationIgnored private var externalSubtitleProviderStreamIDs: [Int: Int] = [:]
    @ObservationIgnored private var sidecarASSHeaderCancellable: AnyCancellable?
    @ObservationIgnored private lazy var assCoordinator = ASSRenderCoordinator(engine: engine)
    @ObservationIgnored private var nowPlayingController: NowPlayingController?
    #if os(iOS)
        @ObservationIgnored private var backgroundRestoreTask: Task<Void, Never>?
        @ObservationIgnored private var backgroundRestoreResumesPlayback = false
    #endif
    @ObservationIgnored private var lastAudibleVolume: Float = 1.0
    @ObservationIgnored private var volumeAttenuation: Float = 1.0
    @ObservationIgnored private var pendingSeekTarget: Double?
    /// Item time shown while a part loads, so the bar does not fall back to where the file starts.
    @ObservationIgnored private var heldPosition: Double?
    @ObservationIgnored private var isChangingPart = false
    @ObservationIgnored private var scrubThumbnailTask: Task<Void, Never>?
    @ObservationIgnored private var scrubAetherTask: Task<Void, Never>?
    @ObservationIgnored private var scrubExtractorDwellTask: Task<Void, Never>?
    @ObservationIgnored private var scrubThumbnailPreparationTask: Task<Void, Never>?
    @ObservationIgnored private var scrubThumbnailProvider: (any ScrubThumbnailProviding)?
    @ObservationIgnored private var scrubFrameExtractor: FrameExtractor?
    @ObservationIgnored private var scrubExtractorRequestGeneration: Int?
    @ObservationIgnored private var scrubGeneratedThumbnailCache: [Int: CGImage] = [:]
    @ObservationIgnored private var scrubGeneratedThumbnailOrder: [Int] = []
    @ObservationIgnored private var scrubPreviewGeneration = 0
    @ObservationIgnored private var activeScrubBucket: Int?
    @ObservationIgnored private var isScrubPreviewing = false
    @ObservationIgnored private var showsScrubThumbnailPreviews = true
    @ObservationIgnored private var generatesMissingScrubThumbnailPreviews = true
    @ObservationIgnored private var showsSubtitlesOnSkipBack = false
    @ObservationIgnored private var skipBackSubtitles = SkipBackSubtitles()
    #if os(iOS) || os(macOS)
        @ObservationIgnored private lazy var pictureInPictureCoordinator = PictureInPictureCoordinator(engine: engine)
    #endif

    private let scrubBucketDuration = 10.0
    private let unavailableThumbnailExtractorDelay: Duration = .milliseconds(250)
    private let failedThumbnailExtractorDelay: Duration = .milliseconds(450)
    private let pendingThumbnailExtractorDelay: Duration = .milliseconds(800)
    private let extractorAvailabilityPollInterval: Duration = .milliseconds(50)
    private let scrubThumbnailWidth = 320
    private let scrubGeneratedThumbnailCacheLimit = 32

    init() {
        do {
            engine = try AetherEngine()
        } catch {
            fatalError("Failed to initialize player engine: \(error)")
        }
        nowPlayingController = NowPlayingController(
            engine: engine,
            commands: NowPlayingController.Commands(
                play: { [weak self] in self?.resume() },
                pause: { [weak self] in self?.pause() },
                togglePlayPause: { [weak self] in self?.togglePlayback() },
                skip: { [weak self] seconds in self?.seek(by: seconds) },
                seek: { [weak self] position in self?.seek(to: position) },
            ),
        )

        observeEngine()
        #if os(iOS) || os(macOS)
            configurePictureInPicture()
        #endif
    }

    func load(
        url: URL,
        httpHeaders: [String: String] = [:],
        startPosition: Double?,
        preferredAudioTrackID: Int?,
        losslessAudio: Bool,
        readAhead: PlaybackReadAhead = .standard,
        spatialAudioLayout: SpatialSpeakerLayout?,
        styledASSSubtitles: Bool,
        mediaIdentifier: String,
        providerStreamIDsByFFIndex: [Int: Int],
        externalSubtitles: [PlayerExternalSubtitle],
        scrubThumbnailSource: ScrubThumbnailSource? = nil,
        partTimeline: PlaybackPartTimeline? = nil,
        showsScrubThumbnailPreviews: Bool = true,
        generatesMissingScrubThumbnailPreviews: Bool = true,
        showsSubtitlesOnSkipBack: Bool = false,
        live: LiveLoadOptions? = nil,
        audioDelayMilliseconds: Int = 0,
        audioShaping: AudioShaping = AudioShaping(),
        autoplay: Bool = true,
        nowPlaying: NowPlayingItem? = nil,
    ) {
        deactivateASSRendering()
        resetScrubPreviewSession()
        self.showsScrubThumbnailPreviews = showsScrubThumbnailPreviews
        self.generatesMissingScrubThumbnailPreviews = generatesMissingScrubThumbnailPreviews
        self.showsSubtitlesOnSkipBack = showsSubtitlesOnSkipBack
        skipBackSubtitles.cancel()
        if showsScrubThumbnailPreviews {
            scrubThumbnailProvider = scrubThumbnailSource.map(Self.makeScrubThumbnailProvider)
        }
        isStopping = false
        hasStartedPlayback = false
        pendingSeekTarget = nil
        isChangingPart = false
        self.partTimeline = partTimeline
        nowPlayingController?.partTimeline = partTimeline
        if let partTimeline {
            let shownPosition = startPosition ?? partTimeline.current.start
            heldPosition = shownPosition
            position = shownPosition
            duration = partTimeline.duration
        } else {
            heldPosition = nil
        }
        let fileStartPosition = startPosition.map { partTimeline?.fileTime(fromItemTime: $0) ?? $0 }
        selectedSubtitleTrackID = nil
        subtitleCues = []
        sourceVideoSize = nil
        displayVideoSize = nil
        activeSubtitleCodec = nil
        self.styledASSSubtitles = styledASSSubtitles
        if mediaIdentifier != self.mediaIdentifier {
            setSubtitleDelay(milliseconds: 0)
        }
        self.mediaIdentifier = mediaIdentifier
        let isLive = live != nil
        hasLiveDVRWindow = (live?.dvrWindowSeconds ?? 0) > 0
        cancelPendingAudioDelay()
        self.audioDelayMilliseconds = PlaybackOffsetRange.audio.clamp(audioDelayMilliseconds)
        let audioDelaySeconds = PlaybackOffset(milliseconds: self.audioDelayMilliseconds).seconds
        self.audioShaping = audioShaping.clamped
        self.providerStreamIDsByFFIndex = providerStreamIDsByFFIndex
        externalSubtitleProviderStreamIDs = [:]
        errorMessage = nil
        nowPlayingController?.begin(nowPlaying, isLive: isLive)

        Task { @MainActor [weak self] in
            guard let self else { return }
            do {
                let sourceProbe = try await engine.load(
                    url: url,
                    startPosition: fileStartPosition,
                    options: LoadOptions(
                        httpHeaders: httpHeaders,
                        audioBridgeMode: losslessAudio ? .lossless : .surroundCompat,
                        objectAudioRendering: spatialAudioLayout.map { .apac($0) } ?? .off,
                        isLive: isLive,
                        dvrWindowSeconds: live?.dvrWindowSeconds,
                        liveJoinProfile: .fastZap,
                        liveJoinStartsImmediately: live?.startsImmediately ?? true,
                        nativeRemoteHLS: live?.nativeRemoteHLS ?? false,
                        preserveASSMarkup: true,
                        prepareNativeSubtitles: Self.preparesNativeSubtitles,
                        probesize: live?.probesize,
                        maxAnalyzeDuration: live?.maxAnalyzeDuration,
                        // Deferred fonts only arrive once 15 s are buffered, so styled ASS would start in system fonts.
                        readsContainerAttachmentsAtOpen: styledASSSubtitles && !isLive,
                        preferredAudioLanguages: live?.preferredAudioLanguages ?? [],
                        externalSubtitles: externalSubtitles.map(\.track),
                        forwardBufferSegments: isLive ? nil : readAhead.forwardBufferSegments,
                        softwarePacketCacheStorage: isLive ? .automatic : readAhead.softwarePacketCacheStorage,
                        autoplay: autoplay && (live?.autoplay ?? true),
                        audioDelaySeconds: audioDelaySeconds,
                        audioShaping: audioShaping,
                        preferredDecodePath: live?.preferredDecodePath ?? .automatic,
                    ),
                    audioSourceStreamIndex: preferredAudioTrackID.map(Int32.init),
                )
                if autoplay, live?.autoplay == false {
                    engine.play()
                }
                releaseHeldPosition()
                if let sourceProbe,
                   sourceProbe.videoWidth > 0,
                   sourceProbe.videoHeight > 0
                {
                    sourceVideoSize = CGSize(
                        width: Int(sourceProbe.videoWidth),
                        height: Int(sourceProbe.videoHeight),
                    )
                }
                let externalEngineTracks = engine.subtitleTracks.filter(\.isExternal)
                if externalEngineTracks.count == externalSubtitles.count {
                    externalSubtitleProviderStreamIDs = Dictionary(
                        uniqueKeysWithValues: zip(externalEngineTracks, externalSubtitles).map {
                            ($0.id, $1.providerStreamID)
                        },
                    )
                } else {
                    ErrorReporter.capture(ExternalSubtitleTrackMappingError())
                }
                if !isCoordinatedPlayback {
                    engine.setRate(playbackRate)
                }
                if !engine.isLive, let scrubThumbnailProvider {
                    scrubThumbnailPreparationTask = Task {
                        await scrubThumbnailProvider.prepare()
                    }
                }
                nowPlayingController?.playbackDidLoad()
                onMediaLoaded?()
            } catch {
                guard !Task.isCancelled, !error.isCancellation else { return }
                heldPosition = nil
                deactivateASSRendering()
                if let live, !live.nativeRemoteHLS, LiveLoadOptions.isDemuxFailure(error),
                   let onLiveDemuxFailure
                {
                    onLiveDemuxFailure(error)
                    return
                }
                if isLive {
                    LiveTVErrorReporting.capture(error, route: live?.route)
                } else {
                    ErrorReporter.capture(error)
                }
                errorMessage = error.localizedDescription
            }
        }
    }

    func togglePlayback() {
        #if os(iOS)
            if needsBackgroundRestore {
                restoreAfterBackground(resumesPlayback: !backgroundRestoreResumesPlayback)
                return
            }
        #endif
        if isCoordinatedPlayback {
            engine.playbackCoordinator.coordinateRateChange(
                to: isPaused ? playbackRate : 0,
                options: [],
            )
        } else {
            engine.togglePlayPause()
        }
    }

    func seekToLiveEdge() {
        Task { await engine.seekToLiveEdge() }
    }

    func pause() {
        #if os(iOS)
            if needsBackgroundRestore {
                backgroundRestoreResumesPlayback = false
                return
            }
        #endif
        if isCoordinatedPlayback {
            engine.playbackCoordinator.coordinateRateChange(to: 0, options: [])
        } else {
            engine.pause()
        }
    }

    func resume() {
        #if os(iOS)
            if needsBackgroundRestore {
                restoreAfterBackground(resumesPlayback: true)
                return
            }
        #endif
        if isCoordinatedPlayback {
            engine.playbackCoordinator.coordinateRateChange(to: playbackRate, options: [])
        } else {
            engine.play()
        }
    }

    #if os(iOS)
        private var needsBackgroundRestore: Bool {
            engine.needsForegroundVideoRestore || backgroundRestoreTask != nil
        }

        /// The engine releases the video of a session left paused in the background; it has to be rebuilt where it
        /// stopped before it can play again.
        /// `nil` keeps the intent of a restore already running, such as a play from the lock screen.
        func restoreAfterBackground(resumesPlayback: Bool? = nil) {
            if let resumesPlayback {
                backgroundRestoreResumesPlayback = resumesPlayback
            }
            guard backgroundRestoreTask == nil, engine.needsForegroundVideoRestore else { return }
            if resumesPlayback == nil {
                backgroundRestoreResumesPlayback = false
            }
            backgroundRestoreTask = Task { [weak self] in
                guard let self else { return }
                do {
                    try await engine.reloadAtCurrentPosition { $0.autoplay = false }
                } catch {
                    guard !Task.isCancelled, !error.isCancellation else { return }
                    backgroundRestoreTask = nil
                    ErrorReporter.capture(error)
                    errorMessage = error.localizedDescription
                    return
                }
                guard !Task.isCancelled else { return }
                backgroundRestoreTask = nil
                if backgroundRestoreResumesPlayback {
                    resume()
                }
            }
        }
    #endif

    /// Where relative seeks start from. `position` only catches up once the engine has taken the seek,
    /// so rapid presses would otherwise restart from the same stale value.
    var seekOrigin: Double {
        pendingSeekTarget ?? position
    }

    func seek(to time: Double) {
        if let restore = skipBackSubtitles.end() {
            applySubtitleTrack(id: restore.trackID)
        }
        performSeek(to: time)
    }

    func seek(by delta: Double) {
        var target = max(0, seekOrigin + delta)
        if !isLive, let duration {
            target = min(target, duration)
        }
        if delta < 0 {
            showSubtitlesForSkipBack(from: seekOrigin, to: target)
        } else if let restore = skipBackSubtitles.skipForward(to: target) {
            applySubtitleTrack(id: restore.trackID)
        }
        performSeek(to: target)
    }

    private func performSeek(to time: Double) {
        if isCoordinatedPlayback {
            engine.playbackCoordinator.coordinateSeek(
                to: CMTime(seconds: time, preferredTimescale: 600),
                options: [],
            )
            return
        }
        var fileTime = time
        if let partTimeline, !isLive {
            // A seek while the next part loads replaces its target.
            guard !isChangingPart else {
                requestPartChange(to: time)
                return
            }
            switch partTimeline.seekAction(to: time) {
            case let .openPart(itemTime):
                requestPartChange(to: itemTime)
                return
            case let .seekInOpenPart(target):
                fileTime = target
                if heldPosition != nil {
                    heldPosition = time
                    position = time
                }
            }
        }
        pendingSeekTarget = time
        Task { @MainActor [weak self] in
            await self?.engine.seek(to: fileTime)
        }
    }

    private func requestPartChange(to itemTime: Double) {
        isChangingPart = true
        heldPosition = itemTime
        position = itemTime
        pendingSeekTarget = itemTime
        onPartChangeRequested?(itemTime)
    }

    /// The part could not be opened: the open one keeps playing where it is.
    func cancelPartChange() {
        guard isChangingPart else { return }
        isChangingPart = false
        heldPosition = nil
        pendingSeekTarget = nil
        position = itemTime(fromEngineTime: engine.clock.currentTime)
    }

    private func releaseHeldPosition() {
        guard heldPosition != nil, !isChangingPart else { return }
        heldPosition = nil
        position = itemTime(fromEngineTime: engine.clock.currentTime)
    }

    private func itemTime(fromEngineTime time: Double) -> Double {
        partTimeline?.itemTime(fromFileTime: time) ?? time
    }

    /// Engine-generated thumbnails only cover the open file.
    private func openFileTime(forItemTime time: Double) -> Double? {
        guard let partTimeline else { return time }
        let span = partTimeline.current
        guard time >= span.start, time < span.end else { return nil }
        return time - span.start
    }

    private static func makeScrubThumbnailProvider(_ source: ScrubThumbnailSource) -> any ScrubThumbnailProviding {
        switch source {
        case let .plex(source):
            PlexBIFThumbnailProvider(source: source)
        case let .jellyfin(source):
            JellyfinTrickplayThumbnailProvider(source: source)
        case let .stacked(source):
            StackedScrubThumbnailProvider(parts: source.parts.map {
                StackedScrubThumbnailProvider.Part(
                    start: $0.start,
                    duration: $0.duration,
                    provider: makeScrubThumbnailProvider($0.source),
                )
            })
        }
    }

    private func showSubtitlesForSkipBack(from origin: Double, to target: Double) {
        guard showsSubtitlesOnSkipBack else { return }
        let activeAudio = engine.audioTracks.first { $0.id == engine.activeAudioTrackIndex }
        let trackID = skipBackSubtitles.skipBack(
            from: origin,
            to: target,
            selectedTrackID: selectedSubtitleTrackID,
            tracks: engine.subtitleTracks.map {
                SkipBackSubtitles.Track(
                    id: $0.id,
                    language: $0.language,
                    isForced: $0.isForced,
                    isCommentary: $0.isCommentary,
                )
            },
            audioLanguage: activeAudio?.language,
        )
        if let trackID {
            applySubtitleTrack(id: trackID)
        }
    }

    func beginScrubPreviewing(at position: Double) {
        guard showsScrubThumbnailPreviews else { return }
        isScrubPreviewing = true
        updateScrubPreview(to: position)
    }

    func updateScrubPreview(to position: Double) {
        guard showsScrubThumbnailPreviews, isScrubPreviewing, position.isFinite else { return }

        let target = max(0, position)
        let bucket = Int(floor(target / scrubBucketDuration))
        let bucketChanged = activeScrubBucket != bucket

        if bucketChanged {
            cancelPendingExtractorFallback()
            activeScrubBucket = bucket
            scrubPreviewGeneration &+= 1
            scrubThumbnailTask?.cancel()
            scrubAetherTask?.cancel()
            scrubPreview = PlayerScrubPreview(
                position: target,
                image: scrubGeneratedThumbnailCache[bucket],
            )
            requestBucketThumbnails(
                target: target,
                bucket: bucket,
                generation: scrubPreviewGeneration,
            )
            scheduleExtractorFallback(
                bucket: bucket,
                generation: scrubPreviewGeneration,
            )
        } else {
            scrubPreview = PlayerScrubPreview(
                position: target,
                image: scrubPreview?.image,
            )
        }
    }

    func endScrubPreviewing() {
        isScrubPreviewing = false
        scrubPreviewGeneration &+= 1
        activeScrubBucket = nil
        scrubThumbnailTask?.cancel()
        scrubThumbnailTask = nil
        scrubAetherTask?.cancel()
        scrubAetherTask = nil
        scrubExtractorDwellTask?.cancel()
        scrubExtractorDwellTask = nil
        cancelInFlightScrubExtraction()
        scrubPreview = nil
    }

    func setPlaybackRate(_ rate: Float) {
        _ = speedBoost.end()
        applyPlaybackRate(rate)
    }

    func beginSpeedBoost(at rate: Float, isLive: Bool, isSharePlay: Bool) {
        guard speedBoost.begin(
            at: rate,
            over: playbackRate,
            isPaused: isPaused,
            isLive: isLive,
            isSharePlay: isSharePlay,
        ) else { return }
        applyPlaybackRate(rate)
    }

    func endSpeedBoost() {
        guard let restoredRate = speedBoost.end() else { return }
        applyPlaybackRate(restoredRate)
    }

    private func applyPlaybackRate(_ rate: Float) {
        playbackRate = rate
        nowPlayingController?.setPlaybackRate(rate)
        if isCoordinatedPlayback {
            engine.playbackCoordinator.coordinateRateChange(to: rate, options: [])
        } else if engine.state != .ended {
            // A new rate restarts the clock that the engine parks at the end; the next load applies it.
            engine.setRate(rate)
        }
    }

    func setVolume(_ newVolume: Float) {
        let clampedVolume = min(max(newVolume, 0), 1)
        volume = clampedVolume
        if clampedVolume > 0 {
            lastAudibleVolume = clampedVolume
        }
        engine.volume = clampedVolume * volumeAttenuation
    }

    /// Scales the output without touching the user's volume, so a fade never shows up on the volume control.
    func setVolumeAttenuation(_ attenuation: Float) {
        volumeAttenuation = min(max(attenuation, 0), 1)
        engine.volume = volume * volumeAttenuation
    }

    func toggleMute() {
        if isMuted {
            setVolume(lastAudibleVolume)
        } else {
            lastAudibleVolume = volume
            setVolume(0)
        }
    }

    var playbackCoordinator: AVDelegatingPlaybackCoordinator {
        engine.playbackCoordinator
    }

    func beginCoordinatedPlayback(
        identifier: String,
        initialTime: Double,
        initialRate: Float = 0,
    ) {
        isCoordinatedPlayback = true
        coordinatedPlaybackIdentifier = identifier
        engine.transitionToCoordinatedPlaybackItem(
            identifier: identifier,
            initialTime: initialTime,
            initialRate: initialRate,
        )
    }

    func reconcileCoordinatedPlaybackAfterLoad(
        identifier: String,
        initialTime: Double,
    ) {
        guard isCoordinatedPlayback,
              coordinatedPlaybackIdentifier == identifier
        else {
            beginCoordinatedPlayback(
                identifier: identifier,
                initialTime: initialTime,
            )
            return
        }

        // The item was already registered when the player attached. Re-registering it here with
        // an initial rate of zero can overwrite a play command that arrived while media loaded.
        // Ask the coordinator to replay its latest session state onto the now-loaded transport.
        engine.playbackCoordinator.reapplyCurrentItemStateToPlaybackControlDelegate()
    }

    func beginCoordinatedPlaybackFromCurrentState(identifier: String) {
        beginCoordinatedPlayback(
            identifier: identifier,
            initialTime: position,
            initialRate: isPaused ? 0 : playbackRate,
        )
    }

    func beginCoordinatedPlaybackResumingFromCurrentState(identifier: String) {
        beginCoordinatedPlayback(
            identifier: identifier,
            initialTime: position,
            initialRate: playbackRate,
        )
    }

    func endCoordinatedPlayback(continueLocally: Bool) {
        let intendedRate = engine.coordinatedPlaybackIntendedRate
        engine.endCoordinatedPlayback()
        isCoordinatedPlayback = false
        coordinatedPlaybackIdentifier = nil
        guard continueLocally else { return }
        if intendedRate > 0 {
            playbackRate = intendedRate
            engine.setRate(intendedRate)
            engine.play()
        } else {
            engine.pause()
        }
    }

    /// Updates the value at once; the engine gets it after a quiet period, because each change
    /// re-anchors playback (a reload of about 0.3 s on the AVPlayer route).
    func setAudioDelay(milliseconds: Int) {
        let clamped = PlaybackOffsetRange.audio.clamp(milliseconds)
        guard clamped != audioDelayMilliseconds else { return }
        audioDelayMilliseconds = clamped
        audioDelayDispatch.submit(clamped, at: .now)
        audioDelayDispatchTask?.cancel()
        let delay = audioDelayDispatch.delay
        audioDelayDispatchTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: delay)
            guard !Task.isCancelled, let self else { return }
            if let pending = audioDelayDispatch.takeIfDue(at: .now) {
                sendAudioDelay(pending)
            }
        }
    }

    /// Sends a pending audio delay without waiting, when the sync bar closes.
    func commitAudioDelay() {
        audioDelayDispatchTask?.cancel()
        audioDelayDispatchTask = nil
        if let pending = audioDelayDispatch.flush() {
            sendAudioDelay(pending)
        }
    }

    /// Each change rebuilds the session at the playhead (about 0.3 s of held picture).
    func setAudioShaping(_ shaping: AudioShaping) {
        audioShaping = shaping.clamped
        engine.setAudioShaping(shaping)
    }

    func setSubtitleDelay(milliseconds: Int) {
        let clamped = PlaybackOffsetRange.subtitles.clamp(milliseconds)
        guard clamped != subtitleDelayMilliseconds else { return }
        subtitleDelayMilliseconds = clamped
        assCoordinator.setSubtitleDelay(seconds: PlaybackOffset(milliseconds: clamped).seconds)
    }

    func selectAudioTrack(id: Int?) {
        guard let id else { return }
        engine.selectAudioTrack(index: id)
    }

    func selectSubtitleTrack(id: Int?, styledASSSubtitles: Bool? = nil) {
        skipBackSubtitles.cancel()
        if let styledASSSubtitles {
            self.styledASSSubtitles = styledASSSubtitles
        }
        applySubtitleTrack(id: id)
    }

    private func applySubtitleTrack(id: Int?) {
        deactivateASSRendering()
        selectedSubtitleTrackID = id
        guard let id else {
            engine.clearSubtitle()
            subtitleCues = []
            activeSubtitleCodec = nil
            return
        }

        let track = engine.subtitleTracks.first { $0.id == id }
        activeSubtitleCodec = track?.codec.lowercased()
        engine.selectSubtitleTrack(index: id)
        subtitleCues = engine.subtitleCues

        guard styledASSSubtitles,
              activeSubtitleCodec == "ass" || activeSubtitleCodec == "ssa"
        else {
            return
        }

        assCoordinator.onRendererChanged = { [weak self] renderer in
            self?.assRenderer = renderer
        }
        if track?.isExternal == true {
            sidecarASSHeaderCancellable = engine.$sidecarASSHeader
                .receive(on: DispatchQueue.main)
                .compactMap(\.self)
                .first()
                .sink { [weak self] header in
                    guard let self else { return }
                    assCoordinator.activate(header: header)
                    assRenderer = assCoordinator.renderer
                }
        } else {
            assCoordinator.activate(header: track?.assHeader)
            assRenderer = assCoordinator.renderer
        }
    }

    func registerExternalSubtitleIfNeeded(
        _ subtitle: PlayerExternalSubtitle,
        styledASSSubtitles: Bool,
    ) throws -> Int {
        if let existingID = externalSubtitleProviderStreamIDs.first(where: {
            $0.value == subtitle.providerStreamID
        })?.key {
            selectSubtitleTrack(id: existingID, styledASSSubtitles: styledASSSubtitles)
            return existingID
        }

        let track = engine.addExternalSubtitleTrack(subtitle.track)
        guard engine.subtitleTracks.contains(where: { $0.id == track.id && $0.isExternal }) else {
            throw ExternalSubtitleRegistrationError()
        }
        externalSubtitleProviderStreamIDs[track.id] = subtitle.providerStreamID
        selectSubtitleTrack(id: track.id, styledASSSubtitles: styledASSSubtitles)
        return track.id
    }

    func trackList() -> [PlayerTrack] {
        let audio = engine.audioTracks.map { track in
            PlayerTrack(
                id: track.id,
                ffIndex: track.id,
                providerStreamID: providerStreamIDsByFFIndex[track.id],
                type: .audio,
                title: track.name,
                language: track.language,
                codec: track.codec,
                isDefault: track.isDefault,
                isForced: track.isForced,
                isHearingImpaired: track.isHearingImpaired,
                isCommentary: track.isCommentary,
                isExternal: track.isExternal,
                isSelected: engine.activeAudioTrackIndex == track.id,
            )
        }

        let subtitles = engine.subtitleTracks.map { track in
            PlayerTrack(
                id: track.id,
                ffIndex: track.isExternal ? nil : track.id,
                providerStreamID: track.isExternal
                    ? externalSubtitleProviderStreamIDs[track.id]
                    : providerStreamIDsByFFIndex[track.id],
                type: .subtitle,
                title: track.name,
                language: track.language,
                codec: track.codec,
                isDefault: track.isDefault,
                isForced: track.isForced,
                isHearingImpaired: track.isHearingImpaired,
                isCommentary: track.isCommentary,
                isExternal: track.isExternal,
                isSelected: skipBackSubtitles.userTrackID(displayedTrackID: selectedSubtitleTrackID) == track.id,
            )
        }

        return audio + subtitles
    }

    func stop() {
        endSpeedBoost()
        #if os(iOS) || os(macOS)
            pictureInPictureCoordinator.stop()
        #endif
        deactivateASSRendering()
        resetScrubPreviewSession()
        isStopping = true
        pendingSeekTarget = nil
        heldPosition = nil
        isChangingPart = false
        isPaused = true
        isBuffering = false
        sourceVideoSize = nil
        displayVideoSize = nil
        activeSubtitleCodec = nil
        selectedSubtitleTrackID = nil
        cancelPendingAudioDelay()
        skipBackSubtitles.cancel()
        #if os(iOS)
            backgroundRestoreTask?.cancel()
            backgroundRestoreTask = nil
        #endif
        nowPlayingController?.stop()
        engine.stop()
    }

    private func sendAudioDelay(_ milliseconds: Int) {
        let reanchors = (videoRoute == .loopback || videoRoute == .software)
            && (engine.state == .playing || engine.state == .paused)
        engine.setAudioDelay(PlaybackOffset(milliseconds: milliseconds).seconds)
        guard reanchors else { return }
        beginApplyingAudioDelay()
    }

    private func beginApplyingAudioDelay() {
        audioDelayApplyPhase = .requested
        isApplyingAudioDelay = true
        audioDelayApplyTimeoutTask?.cancel()
        audioDelayApplyTimeoutTask = Task { @MainActor [weak self] in
            // A re-anchor that never leaves the playing state (or hangs) must not leave the label up.
            try? await Task.sleep(for: .seconds(1))
            guard !Task.isCancelled, let self else { return }
            if audioDelayApplyPhase == .requested {
                endApplyingAudioDelay()
                return
            }
            try? await Task.sleep(for: .seconds(4))
            guard !Task.isCancelled else { return }
            endApplyingAudioDelay()
        }
    }

    private func updateAudioDelayApplyPhase() {
        guard audioDelayApplyPhase != .idle else { return }
        let isSettled = !engine.isSeeking && (engine.state == .playing || engine.state == .paused)
        switch audioDelayApplyPhase {
        case .requested where !isSettled:
            audioDelayApplyPhase = .reanchoring
        case .reanchoring where isSettled:
            endApplyingAudioDelay()
        default:
            break
        }
    }

    private func endApplyingAudioDelay() {
        audioDelayApplyTimeoutTask?.cancel()
        audioDelayApplyTimeoutTask = nil
        audioDelayApplyPhase = .idle
        isApplyingAudioDelay = false
    }

    private func cancelPendingAudioDelay() {
        audioDelayDispatchTask?.cancel()
        audioDelayDispatchTask = nil
        _ = audioDelayDispatch.flush()
        endApplyingAudioDelay()
    }

    #if os(iOS) || os(macOS)
        func startPictureInPicture() {
            pictureInPictureCoordinator.start()
        }

        func setPictureInPictureEnabled(_ enabled: Bool) {
            pictureInPictureCoordinator.isEnabled = enabled
        }

        private func configurePictureInPicture() {
            pictureInPictureCoordinator.onAvailabilityChanged = { [weak self] showsControl, isAvailable in
                self?.showsPictureInPictureControl = showsControl
                self?.isPictureInPictureAvailable = isAvailable
            }
            pictureInPictureCoordinator.onActivityChanged = { [weak self] isActive, isTransitioning in
                self?.isPictureInPictureActive = isActive
                self?.isPictureInPictureTransitioning = isTransitioning
            }
            pictureInPictureCoordinator.onRestoreUserInterface = { [weak self] in
                self?.onPictureInPictureRestoreRequested?()
            }
            pictureInPictureCoordinator.onStartFailed = { [weak self] in
                self?.onPictureInPictureStartFailed?()
            }
        }
    #endif

    private func deactivateASSRendering() {
        sidecarASSHeaderCancellable?.cancel()
        sidecarASSHeaderCancellable = nil
        assCoordinator.deactivate()
        assRenderer = nil
    }

    private func isCurrentScrubBucket(generation: Int, bucket: Int) -> Bool {
        isScrubPreviewing
            && scrubPreviewGeneration == generation
            && activeScrubBucket == bucket
    }

    private func requestBucketThumbnails(
        target: Double,
        bucket: Int,
        generation: Int,
    ) {
        if let scrubThumbnailProvider {
            scrubThumbnailTask = Task { @MainActor [weak self, scrubThumbnailProvider] in
                let thumbnail = await scrubThumbnailProvider.thumbnail(at: target)
                guard let self,
                      let thumbnail,
                      isCurrentScrubBucket(generation: generation, bucket: bucket)
                else {
                    return
                }
                scrubPreview = PlayerScrubPreview(
                    position: scrubPreview?.position ?? target,
                    image: thumbnail.image,
                )
                cancelPendingExtractorFallback()
            }
        }

        guard let bucketPosition = openFileTime(forItemTime: Double(bucket) * scrubBucketDuration) else { return }
        scrubAetherTask = Task { @MainActor [weak self] in
            guard let self, scrubPreview?.image == nil else { return }
            let image = await engine.scrubThumbnail(
                atSeconds: bucketPosition,
                maxWidth: scrubThumbnailWidth,
            )
            guard let image,
                  isCurrentScrubBucket(generation: generation, bucket: bucket),
                  scrubPreview?.image == nil
            else {
                return
            }
            scrubPreview = PlayerScrubPreview(
                position: scrubPreview?.position ?? target,
                image: image,
            )
            cancelPendingExtractorFallback()
        }
    }

    private func scheduleExtractorFallback(
        bucket: Int,
        generation: Int,
    ) {
        scrubExtractorDwellTask?.cancel()
        scrubExtractorDwellTask = nil
        guard generatesMissingScrubThumbnailPreviews,
              scrubPreview?.image == nil,
              !engine.isLive,
              let extractorPosition = openFileTime(forItemTime: Double(bucket) * scrubBucketDuration)
        else {
            return
        }

        scrubExtractorDwellTask = Task { @MainActor [weak self] in
            guard let self else { return }
            let startedAt = ContinuousClock.now
            while true {
                do {
                    try await Task.sleep(for: extractorAvailabilityPollInterval)
                } catch {
                    return
                }
                let requiredDelay = await extractorDelayForCurrentThumbnailState()
                if startedAt.duration(to: ContinuousClock.now) >= requiredDelay {
                    break
                }
            }
            guard isCurrentScrubBucket(generation: generation, bucket: bucket),
                  scrubPreview?.image == nil,
                  !engine.isLive
            else {
                return
            }

            let extractor: FrameExtractor
            if let scrubFrameExtractor {
                extractor = scrubFrameExtractor
            } else {
                guard let newExtractor = engine.makeFrameExtractor() else { return }
                scrubFrameExtractor = newExtractor
                extractor = newExtractor
            }

            scrubExtractorRequestGeneration = generation
            let extractedImage = await extractor.thumbnail(
                at: extractorPosition,
                maxWidth: scrubThumbnailWidth,
            )
            if scrubExtractorRequestGeneration == generation {
                scrubExtractorRequestGeneration = nil
            }
            guard let extractedImage,
                  isCurrentScrubBucket(generation: generation, bucket: bucket),
                  scrubPreview?.image == nil
            else {
                return
            }
            storeGeneratedThumbnail(extractedImage, for: bucket)
            scrubPreview = PlayerScrubPreview(
                position: scrubPreview?.position ?? Double(bucket) * scrubBucketDuration,
                image: extractedImage,
            )
        }
    }

    private func extractorDelayForCurrentThumbnailState() async -> Duration {
        guard let scrubThumbnailProvider else {
            return unavailableThumbnailExtractorDelay
        }
        switch await scrubThumbnailProvider.availability() {
        case .unavailable:
            return unavailableThumbnailExtractorDelay
        case .temporarilyFailed:
            return failedThumbnailExtractorDelay
        case .loading, .ready:
            return pendingThumbnailExtractorDelay
        }
    }

    private func cancelPendingExtractorFallback() {
        scrubExtractorDwellTask?.cancel()
        scrubExtractorDwellTask = nil
        cancelInFlightScrubExtraction()
    }

    private func storeGeneratedThumbnail(_ image: CGImage, for bucket: Int) {
        if scrubGeneratedThumbnailCache[bucket] == nil {
            scrubGeneratedThumbnailOrder.append(bucket)
        }
        scrubGeneratedThumbnailCache[bucket] = image

        while scrubGeneratedThumbnailOrder.count > scrubGeneratedThumbnailCacheLimit {
            let expiredBucket = scrubGeneratedThumbnailOrder.removeFirst()
            scrubGeneratedThumbnailCache[expiredBucket] = nil
        }
    }

    private func resetScrubPreviewSession() {
        isScrubPreviewing = false
        scrubPreviewGeneration &+= 1
        activeScrubBucket = nil
        scrubThumbnailTask?.cancel()
        scrubThumbnailTask = nil
        scrubAetherTask?.cancel()
        scrubAetherTask = nil
        scrubExtractorDwellTask?.cancel()
        scrubExtractorDwellTask = nil
        scrubThumbnailPreparationTask?.cancel()
        scrubThumbnailPreparationTask = nil
        scrubPreview = nil
        scrubExtractorRequestGeneration = nil
        scrubGeneratedThumbnailCache = [:]
        scrubGeneratedThumbnailOrder = []

        if let scrubThumbnailProvider {
            self.scrubThumbnailProvider = nil
            Task {
                await scrubThumbnailProvider.cancel()
            }
        }
        if let extractor = scrubFrameExtractor {
            scrubFrameExtractor = nil
            Task {
                await extractor.shutdown()
            }
        }
    }

    private func cancelInFlightScrubExtraction() {
        guard scrubExtractorRequestGeneration != nil,
              let extractor = scrubFrameExtractor
        else {
            return
        }
        scrubExtractorRequestGeneration = nil
        scrubFrameExtractor = nil
        Task {
            await extractor.shutdown()
        }
    }

    func playbackStatistics(context: PlaybackStatisticsContext) -> PlaybackStatistics {
        let audioTrack = engine.activeAudioTrackIndex.flatMap { index in
            engine.audioTracks.first { $0.id == index }
        }
        return PlaybackStatistics(PlaybackStatisticsSource(
            context: context,
            videoRoute: engine.videoRoute,
            containerFormat: engine.sourceContainerFormat,
            videoCodec: engine.sourceVideoCodecName,
            videoStreamFormat: engine.sourceVideoStreamFormat,
            decodedVideoFormat: engine.decodedVideoFormat,
            sourceVideoSize: sourceVideoSize,
            displayVideoSize: displayVideoSize,
            frameRate: engine.sourceVideoFrameRate,
            videoBitrate: engine.sourceVideoBitrate,
            sourceVideoFormat: engine.sourceVideoFormat,
            presentedVideoFormat: engine.videoFormat,
            dolbyVisionProfile: engine.sourceDVProfile,
            dolbyVisionConversion: engine.dolbyVisionConversion,
            videoDecoder: engine.activeVideoDecoder,
            audioTrack: audioTrack,
            audioDecoder: engine.activeAudioDecoder,
            audioDelivery: engine.audioDelivery,
            subtitleCodec: activeSubtitleCodec,
            subtitleRenderer: statisticsSubtitleRenderer(burnsSubtitles: context.burnsSubtitles),
            bufferedAhead: isLive ? nil : bufferedAhead,
            telemetry: engine.diagnostics.liveTelemetry,
        ))
    }

    private func statisticsSubtitleRenderer(burnsSubtitles: Bool) -> PlaybackStatisticsSubtitleRenderer? {
        if burnsSubtitles {
            return .burnedIn
        }
        guard let selectedSubtitleTrackID,
              let track = engine.subtitleTracks.first(where: { $0.id == selectedSubtitleTrackID })
        else {
            return nil
        }
        if track.isNativelyRenderedSubtitle {
            return .native
        }
        return assRenderer == nil ? .overlay : .styled
    }

    private func observeEngine() {
        #if os(iOS)
            // Without this the system pauses a player showing video as soon as the app leaves the foreground.
            engine.$currentAVPlayer
                .receive(on: DispatchQueue.main)
                .sink { $0?.audiovisualBackgroundPlaybackPolicy = .continuesIfPossible }
                .store(in: &cancellables)
        #endif

        engine.$currentAVPlayerItem
            .map { item -> AnyPublisher<CGSize, Never> in
                guard let item else { return Just(.zero).eraseToAnyPublisher() }
                return item.publisher(for: \.presentationSize).eraseToAnyPublisher()
            }
            .switchToLatest()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] size in
                guard size.width > 0, size.height > 0 else { return }
                self?.displayVideoSize = size
            }
            .store(in: &cancellables)

        engine.$softwareDisplaySize
            .receive(on: DispatchQueue.main)
            .sink { [weak self] size in
                guard let size, size.width > 0, size.height > 0 else { return }
                self?.displayVideoSize = size
            }
            .store(in: &cancellables)

        engine.$state
            .receive(on: DispatchQueue.main)
            .sink { [weak self] state in
                self?.handleState(state)
                self?.updateAudioDelayApplyPhase()
            }
            .store(in: &cancellables)

        engine.$isSeeking
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                self?.updateAudioDelayApplyPhase()
            }
            .store(in: &cancellables)

        engine.$videoRoute
            .receive(on: DispatchQueue.main)
            .sink { [weak self] in self?.videoRoute = $0 }
            .store(in: &cancellables)

        engine.$audioShapingState
            .receive(on: DispatchQueue.main)
            .sink { [weak self] in self?.audioShapingState = $0 }
            .store(in: &cancellables)

        engine.$isBuffering
            .receive(on: DispatchQueue.main)
            .sink { [weak self] isBuffering in
                guard let self else { return }
                self.isBuffering = isBuffering || engine.isWaitingForCoordinatedPlayback
            }
            .store(in: &cancellables)

        engine.$isWaitingForCoordinatedPlayback
            .receive(on: DispatchQueue.main)
            .sink { [weak self] isWaiting in
                guard let self else { return }
                isBuffering = engine.isBuffering || isWaiting
            }
            .store(in: &cancellables)

        engine.clock.$currentTime
            .receive(on: DispatchQueue.main)
            .sink { [weak self] time in
                guard let self, heldPosition == nil else { return }
                position = itemTime(fromEngineTime: time)
                if let restore = skipBackSubtitles.observe(position: position) {
                    applySubtitleTrack(id: restore.trackID)
                }
            }
            .store(in: &cancellables)

        engine.seekEvents
            .receive(on: DispatchQueue.main)
            .sink { [weak self] event in
                switch event.outcome {
                case .landed, .stalled, .rejected:
                    self?.pendingSeekTarget = nil
                case .began, .superseded:
                    break
                }
            }
            .store(in: &cancellables)

        engine.clock.$sourceTime
            .receive(on: DispatchQueue.main)
            .sink { [weak self] time in
                self?.sourcePosition = time
            }
            .store(in: &cancellables)

        engine.clock.$bufferedPosition
            .receive(on: DispatchQueue.main)
            .sink { [weak self] bufferedPosition in
                guard let self else { return }
                bufferedAhead = max(0, bufferedPosition - engine.clock.currentTime)
            }
            .store(in: &cancellables)

        engine.$duration
            .receive(on: DispatchQueue.main)
            .sink { [weak self] duration in
                guard let self else { return }
                self.duration = partTimeline?.duration ?? (duration > 0 ? duration : nil)
            }
            .store(in: &cancellables)

        engine.$isLive
            .receive(on: DispatchQueue.main)
            .sink { [weak self] in self?.isLive = $0 }
            .store(in: &cancellables)

        engine.clock.$liveEdgeTime
            .receive(on: DispatchQueue.main)
            .sink { [weak self] in self?.liveEdgeTime = $0 }
            .store(in: &cancellables)

        engine.clock.$behindLiveSeconds
            .receive(on: DispatchQueue.main)
            .sink { [weak self] in self?.behindLiveSeconds = $0 }
            .store(in: &cancellables)

        engine.clock.$isAtLiveEdge
            .receive(on: DispatchQueue.main)
            .sink { [weak self] in self?.isAtLiveEdge = $0 }
            .store(in: &cancellables)

        engine.clock.$seekableLiveRange
            .receive(on: DispatchQueue.main)
            .sink { [weak self] in self?.seekableLiveRange = $0 }
            .store(in: &cancellables)

        engine.$videoFormat
            .receive(on: DispatchQueue.main)
            .sink { [weak self] format in
                self?.videoFormatBadge = Self.videoFormatBadge(for: format)
            }
            .store(in: &cancellables)

        engine.$subtitleCues
            .receive(on: DispatchQueue.main)
            .sink { [weak self] cues in
                guard let self else { return }
                subtitleCues = cues
                subtitleMaxCueDuration = cues.reduce(60.0) {
                    max($0, $1.endTime - $1.startTime)
                }
            }
            .store(in: &cancellables)
    }

    private func handleState(_ state: PlaybackState) {
        switch state {
        case .playing:
            hasStartedPlayback = true
            isPaused = false
        case .paused:
            isPaused = true
            endSpeedBoost()
        case .loading, .seeking:
            break
        case let .error(message):
            deactivateASSRendering()
            errorMessage = message
        case .ended:
            isPaused = false
            endSpeedBoost()
            guard hasStartedPlayback, !isStopping, !isChangingPart else { return }
            hasStartedPlayback = false
            if let next = partTimeline?.next {
                requestPartChange(to: next.start)
                return
            }
            onPlaybackEnded?()
        case .idle:
            isPaused = isStopping
        }
    }

    private static func videoFormatBadge(for format: VideoFormat) -> PlayerVideoFormatBadge? {
        switch format {
        case .sdr:
            nil
        case .hdr10:
            .hdr10
        case .hdr10Plus:
            .hdr10Plus
        case .dolbyVision:
            .dolbyVision
        case .hlg:
            .hlg
        }
    }

    private static var preparesNativeSubtitles: Bool {
        #if os(iOS) || os(macOS)
            true
        #else
            false
        #endif
    }
}

private enum AudioDelayApplyPhase {
    case idle
    case requested
    case reanchoring
}

struct ExternalSubtitleTrackMappingError: LocalizedError {
    var errorDescription: String? {
        "AetherEngine returned an unexpected external subtitle track table."
    }
}

struct ExternalSubtitleRegistrationError: LocalizedError {
    var errorDescription: String? {
        String(localized: "subtitles.search.activation.error")
    }
}

struct PlayerSurfaceView: View {
    let controller: PlayerController
    var zoomScale = 1.0

    var body: some View {
        AetherPlayerSurface(engine: controller.engine)
            .scaleEffect(zoomScale)
            .clipped()
    }
}
