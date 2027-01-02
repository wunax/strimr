import SwiftUI

struct PlayerView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @Environment(SessionManager.self) private var sessionManager
    @Environment(SettingsManager.self) private var settingsManager
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(SharePlayCoordinator.self) private var sharePlayCoordinator
    @Environment(OfflineCoordinator.self) private var offlineCoordinator
    @Environment(\.accessibilityVoiceOverEnabled) private var isVoiceOverEnabled
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @State var viewModel: PlayerViewModel
    @State private var playerController = PlayerController()
    @State private var controlsVisible = true
    @State private var hideControlsWorkItem: DispatchWorkItem?
    @State private var feedbackWorkItem: DispatchWorkItem?
    @State private var feedbackMessage: String?
    @State private var feedbackSystemImage: String?
    @State private var isScrubbing = false
    @State private var videoFormatBadge: PlayerVideoFormatBadge?
    @State private var sheetPresentation = IsolatedSheetPresentation<PlayerSheet>()
    @State private var audioTracks: [PlayerTrack] = []
    @State private var subtitleTracks: [PlayerTrack] = []
    @State private var settingsAudioTracks: [PlaybackSettingsTrack] = []
    @State private var settingsSubtitleTracks: [PlaybackSettingsTrack] = []
    @State private var selectedAudioTrackID: Int?
    @State private var selectedSubtitleTrackID: Int?
    /// Set once the media is loaded, and changes with each new media, which starts the automatic subtitle search.
    @State private var automaticSubtitleSearchKey: String?
    @State private var automaticSubtitleToast: Toast?
    @State private var pendingRecoveryAudioProviderStreamID: Int?
    @State private var pendingRecoverySubtitleProviderStreamID: Int?
    @State private var pendingRecoveryAudioTrackID: Int?
    @State private var pendingRecoverySubtitleTrackID: Int?
    @State private var shouldRestoreTracksAfterLoad = false
    @State private var playbackRate: Float = 1.0
    @State private var appliedPreferredAudio = false
    @State private var appliedPreferredSubtitle = false
    @State private var appliedResumeOffset = false
    @State private var awaitingMediaLoad = false
    @State private var timelinePosition = 0.0
    @State private var showingTerminationAlert = false
    @State private var terminationAlertMessage = ""
    @State private var subtitleSearchErrorMessage = ""
    @State private var showingSubtitleSearchError = false
    @State private var isControlsLocked = false
    @State private var didConsiderAutomaticRotation = false
    @State private var wasLandscapeWhenLeavingForeground = false
    @State private var restoresAutomaticRotationOnReturn = false
    @State private var lastPinchInteraction: ContinuousClock.Instant?
    @State private var isLandscape = false
    @GestureState private var isPinching = false
    @State private var pinchStartZoomScale: Double?
    @State private var videoZoomFillCrossings = 0
    @State private var videoAreaSize = CGSize.zero
    @State private var bottomSafeAreaInset: CGFloat = 0
    @State private var layoutMode = PlayerLayoutMode.fullScreen
    @State private var hinge = PlayerHingeState.unavailable
    @State private var isTabletopLocked = false
    @State private var isShowingSharePlayExitPrompt = false
    @State private var activePlaybackURL: URL?
    @State private var needsPlaybackReloadAfterBackground = false
    @State private var backgroundPlaybackPosition: Double?
    @State private var wasPlayingBeforeBackground = false
    @State private var shouldResumeAfterMediaLoad = false
    @State private var shouldPauseAfterMediaLoad = false
    @State private var isRecoveringServerAccess = false
    @State private var isShowingServerRecoveryAlert = false
    @State private var isShowingInfoPanel = false
    @State private var isShowingLiveChannels = false
    @State private var liveRecordingRequest: LiveTVRecordingAction?
    @State private var liveRecordingOptionsProgram: LiveTVProgram?
    @State private var infoPanelTab = PlayerInfoTab.info
    @State private var serverRecoveryError: MediaServerAccessRecoveryError?
    @State private var lastReloadedServerAccessGeneration = -1
    @State private var nextEpisodePresentation = NextEpisodePresentation()
    @State private var sleepTimer = SleepTimer()
    @State private var pauseScreen = PauseScreenPresentation()
    @State private var qualityNoticeMessage: String?
    @State private var offlineHandoff: LocalPlaybackRequest?
    @State private var isShowingOfflineInterruption = false
    @State private var activeOffsetBar: PlaybackOffsetKind?
    @State private var isTracksMenuPresented = false
    @State private var isShowingSubtitleAppearance = false
    @State private var doubleTapSeek = DoubleTapSeek()
    @State private var tapAreaWidth = 0.0
    @State private var tapAreaHeight = 0.0
    @State private var systemLevels = PlayerSystemLevels()
    @State private var dragIntent: PlayerDragIntent?
    @GestureState private var isDragging = false
    @State private var levelIndicator: PlayerLevelIndicator?
    @State private var levelIndicatorWorkItem: DispatchWorkItem?
    @State private var showsPlaybackStatistics = false

    private let controlsHideDelay: TimeInterval = 3.0
    private var seekBackwardInterval: Double {
        Double(settingsManager.playback.seekBackwardSeconds)
    }

    private var timelineSkipSegments: [SkipSegment] {
        settingsManager.playback.showSkipSegmentsOnTimeline ? viewModel.markers : []
    }

    private var seekForwardInterval: Double {
        Double(settingsManager.playback.seekForwardSeconds)
    }

    init(viewModel: PlayerViewModel) {
        _viewModel = State(initialValue: viewModel)
    }

    var body: some View {
        configuredPlayerView
    }

    private var configuredPlayerView: some View {
        let base = AnyView(
            PlayerFoldLayout(
                mode: $layoutMode,
                hinge: $hinge,
                isPictureInPictureActive: playerController.isPictureInPictureActive
                    || playerController.isPictureInPictureTransitioning,
            ) {
                playerScene
            } videoOverlay: {
                tabletopVideoOverlay
            } controls: {
                tabletopControls
            }
            .statusBarHidden()
            .onGeometryChange(for: Bool.self) { $0.size.width > $0.size.height } action: { isLandscape in
                self.isLandscape = isLandscape
            }
            .overlay {
                if !layoutMode.isTabletop {
                    playerOverlay
                }
            }
            .overlay(alignment: .bottom) {
                if !layoutMode.isTabletop {
                    infoPanelOverlay
                }
            },
        )

        let lifecycle = AnyView(
            base
                .onAppear {
                    playerController.onMediaLoaded = handleMediaLoaded
                    playerController.onLiveDemuxFailure = fallBackToServerTranscode
                    playerController.onPlaybackEnded = handlePlaybackEnded
                    playerController.onPartChangeRequested = openPart(at:)
                    doubleTapSeek.onCommit = commitDoubleTapSeek
                    playerController.onPictureInPictureStartFailed = {
                        guard scenePhase == .background else { return }
                        pauseForBackgroundIfNeeded()
                        preparePlaybackForBackground()
                    }
                    playerController.setPictureInPictureEnabled(settingsManager.playback.pictureInPicture)
                    didConsiderAutomaticRotation = false
                    rotateAutomaticallyIfNeeded()
                    configureSleepTimer()
                    showControls(temporarily: true)
                    if activePlaybackURL == nil {
                        playbackRate = viewModel.initialPlaybackRate(
                            settings: settingsManager.playback,
                            isSharePlay: sharePlayCoordinator.isInSession,
                        )
                    }
                    playerController.setPlaybackRate(playbackRate)
                    if sharePlayCoordinator.isInSession {
                        sharePlayCoordinator.attachPlayer(
                            playerController,
                            ratingKey: viewModel.currentRatingKey,
                        )
                    }
                    startPlaybackIfNeeded(url: viewModel.playbackURL)
                }
                .onDisappear {
                    nextEpisodePresentation.cancel()
                    sleepTimer.cancel()
                    pauseScreen.cancel()
                    viewModel.handleStop()
                    playerController.onPictureInPictureStartFailed = nil
                    hideControlsWorkItem?.cancel()
                    feedbackWorkItem?.cancel()
                    doubleTapSeek.cancel()
                    levelIndicatorWorkItem?.cancel()
                    systemLevels.detach()
                    playerController.stop()
                    AppDelegate.orientationLock = .all
                    isControlsLocked = false
                    if sharePlayCoordinator.isInSession {
                        sharePlayCoordinator.leave()
                    }
                    sharePlayCoordinator.detachPlayer(playerController)
                }
                .task {
                    viewModel.liveRoutePreference = settingsManager.playback
                        .transcodeLiveTV ? .serverTranscode : .automatic
                    await viewModel.load(quality: settingsManager.playback.qualityPreset)
                }
                .task(id: automaticSubtitleSearchKey) {
                    await searchMissingSubtitle()
                }
                .toast($automaticSubtitleToast),
        )

        let playbackObservers = AnyView(
            lifecycle
                .onChange(of: viewModel.playbackURL) { _, newURL in
                    startPlaybackIfNeeded(url: newURL)
                }
                .onChange(of: playerController.isPaused) { _, isPaused in
                    syncPlaybackState()
                    sleepTimer.handlePlaybackStateChange(isPaused: isPaused)
                    if layoutMode.isTabletop, !isTabletopLocked {
                        showControls(temporarily: true)
                    }
                }
                .onChange(of: playerController.isBuffering) { _, _ in
                    syncPlaybackState()
                }
                .onChange(of: playerController.position) { _, newValue in
                    viewModel.handlePlaybackPosition(newValue, isScrubbing: isScrubbing)
                    handleAutomaticMarkerSkipIfNeeded()
                    sleepTimer.handlePosition(
                        newValue,
                        duration: playerController.duration ?? viewModel.duration,
                        chapters: viewModel.chapters,
                    )
                }
                .onChange(of: playerController.duration) { _, newValue in
                    viewModel.handlePlaybackDuration(newValue)
                }
                .onChange(of: playerController.bufferedAhead) { _, newValue in
                    viewModel.handleBufferedAhead(newValue)
                }
                .onChange(of: playerController.videoFormatBadge) { _, newValue in
                    videoFormatBadge = newValue
                }
                .onChange(of: playerController.errorMessage) { _, newValue in
                    guard let newValue else { return }
                    Task { await handlePlaybackError(newValue) }
                }
                .onChange(of: viewModel.position) { _, newValue in
                    guard !isScrubbing else { return }
                    timelinePosition = newValue
                }
                .onChange(of: timelinePosition) { _, newValue in
                    guard isScrubbing else { return }
                    playerController.updateScrubPreview(to: newValue)
                }
                .onChange(of: viewModel.terminationMessage) { _, newValue in
                    guard let newValue else { return }
                    terminationAlertMessage = newValue
                    showingTerminationAlert = true
                    playerController.pause()
                }
                .onChange(of: viewModel.serverAccessGeneration) { _, generation in
                    Task { await reloadPlaybackAfterServerAccessChange(generation) }
                }
                .onChange(of: viewModel.serverAccessRecoveryError) { _, error in
                    guard let error else { return }
                    presentServerRecoveryError(error)
                }
                .onChange(of: scenePhase) { oldValue, newValue in
                    handleScenePhaseChange(newValue)
                    prepareAutomaticRotation(from: oldValue, to: newValue)
                    rotateAutomaticallyIfNeeded()
                }
                .onChange(of: playerController.displayVideoSize) { _, _ in
                    rotateAutomaticallyIfNeeded()
                }
                .onChange(of: playerController.isPictureInPictureActive) { _, _ in
                    rotateAutomaticallyIfNeeded()
                }
                .onChange(of: isStreamingServerUnreachable) { _, isUnreachable in
                    guard isUnreachable else { return }
                    handleStreamingServerLost()
                },
        )

        let sessionObservers = AnyView(
            playbackObservers
                .onChange(of: sharePlayCoordinator.activityChangeID) { _, _ in
                    guard let activity = sharePlayCoordinator.activity,
                          activity.ratingKey != viewModel.currentRatingKey
                    else { return }
                    Task { await startPlayback(for: activity) }
                }
                .onChange(of: sharePlayCoordinator.isInSession) { _, isInSession in
                    if isInSession {
                        sleepTimer.cancel()
                        playerController.endSpeedBoost()
                    }
                }
                .onChange(of: sleepTimer.isPromptPresented) { _, isPresented in
                    if isPresented {
                        sheetPresentation.item = nil
                        isShowingSubtitleAppearance = false
                        hideInfoPanel()
                        hideControls()
                    }
                }
                .onChange(of: nextEpisodePresentation.isPresented) { _, isPresented in
                    guard isPresented else { return }
                    withAnimation(Motion.animation(Motion.panel, reduceMotion: reduceMotion)) {
                        isShowingInfoPanel = false
                    }
                },
        )

        return sessionObservers
            .overlay {
                IsolatedSheetPresentationHost(
                    presentation: sheetPresentation,
                    refreshID: PlayerSheetRefreshID(
                        playbackRate: playbackRate,
                        videoZoom: playerController.videoZoom,
                    ),
                    onDismiss: { showControls(temporarily: true) },
                ) { sheet in
                    switch sheet {
                    case .settings:
                        playbackSettingsSheet
                            .presentationDetents([.medium])
                    case .subtitleSearch:
                        subtitleSearchSheet
                    }
                }
                .equatable()
            }
            .alert("player.termination.title", isPresented: $showingTerminationAlert) {
                Button("player.termination.dismiss") {
                    dismissPlayer(force: true)
                }
            } message: {
                Text(terminationAlertMessage)
            }
            .alert("offline.player.interrupted.title", isPresented: $isShowingOfflineInterruption) {
                if let offlineHandoff {
                    Button("offline.player.resumeDownloaded") {
                        self.offlineHandoff = nil
                        Task { await startPlayback(using: PlayerViewModel(request: offlineHandoff)) }
                    }
                }
                Button("player.termination.dismiss", role: .cancel) {
                    offlineHandoff = nil
                    dismissPlayer(force: true)
                }
            } message: {
                Text(offlineHandoff == nil
                    ? "offline.player.interrupted.message"
                    : "offline.player.interrupted.downloadedMessage")
            }
            .alert("subtitles.search.activation.error", isPresented: $showingSubtitleSearchError) {
                Button("common.actions.done", role: .cancel) {}
            } message: {
                Text(subtitleSearchErrorMessage)
            }
            .alert("player.serverRecovery.title", isPresented: $isShowingServerRecoveryAlert) {
                Button("common.actions.retry") {
                    Task { await retryServerAccessRecovery() }
                }
                Button("player.serverRecovery.exitPlayer") {
                    Task { await exitAfterServerAccessFailure() }
                }
            } message: {
                Text(serverRecoveryMessage)
            }
            .alert(
                "player.settings.quality",
                isPresented: Binding(
                    get: { qualityNoticeMessage != nil },
                    set: {
                        if !$0 {
                            qualityNoticeMessage = nil
                        }
                    },
                ),
            ) {
                Button("common.actions.done") { qualityNoticeMessage = nil }
            } message: {
                Text(qualityNoticeMessage ?? "")
            }
            .alert(
                Text(viewModel.launchNotice ?? ""),
                isPresented: Binding(
                    get: { viewModel.launchNotice != nil },
                    set: {
                        if !$0 {
                            viewModel.launchNotice = nil
                        }
                    },
                ),
            ) {
                Button("common.actions.done") { viewModel.launchNotice = nil }
            }
            .liveTVRecordingFlow(
                viewModel: viewModel,
                request: $liveRecordingRequest,
                optionsProgram: $liveRecordingOptionsProgram,
            ) { message, systemImage in
                showFeedbackMessage(message, systemImage: systemImage)
            }
            .confirmationDialog("sharePlay.leave.title", isPresented: $isShowingSharePlayExitPrompt) {
                Button("sharePlay.leave.action", role: .destructive) {
                    sharePlayCoordinator.leave()
                    dismissPlayer(force: true)
                }

                Button("common.actions.cancel", role: .cancel) {}
            } message: {
                Text("sharePlay.leave.message")
            }
            .onChange(of: isPauseScreenEligible, initial: true) { _, isEligible in
                pauseScreen.update(isEligible: isEligible)
            }
            .onChange(of: pauseScreen.isPresented) { _, isPresented in
                if isPresented {
                    hideControls()
                }
            }
            .onChange(of: isControlsLocked && canLockOrientation) { _, locksOrientation in
                if locksOrientation {
                    AppDelegate.lockToCurrentOrientation()
                } else {
                    AppDelegate.orientationLock = .all
                }
            }
            .onChange(of: layoutMode.isTabletop) { _, isTabletop in
                if isTabletop {
                    isTabletopLocked = isControlsLocked
                    isControlsLocked = false
                } else {
                    isControlsLocked = isTabletopLocked
                    isTabletopLocked = false
                }
                showControls(temporarily: true)
            }
    }

    private var isPauseScreenEligible: Bool {
        settingsManager.playback.showInfoWhenPaused
            && playerController.isPaused
            && !playerController.isBuffering
            && viewModel.media != nil
            && !isScrubbing
            && !isVoiceOverEnabled
            && !playerController.isPictureInPictureActive
            && !playerController.isPictureInPictureTransitioning
            && sheetPresentation.item == nil
            && !isTracksMenuPresented
            && !isShowingSubtitleAppearance
            && !isShowingInfoPanel
            && activeOffsetBar == nil
            && viewModel.activeSkipMarker == nil
            && !nextEpisodePresentation.isPresented
            && !sleepTimer.isPromptPresented
            && !isRecoveringServerAccess
            && !showingTerminationAlert
            && !isShowingOfflineInterruption
            && !showingSubtitleSearchError
            && !isShowingServerRecoveryAlert
            && qualityNoticeMessage == nil
            && viewModel.launchNotice == nil
            && !isShowingSharePlayExitPrompt
            && !layoutMode.isTabletop
    }

    private var playerScene: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            PlayerSurfaceView(controller: playerController, zoomScale: videoZoomScale)
                .onAppear {
                    showControls(temporarily: true)
                }
                .ignoresSafeArea()
                .onGeometryChange(for: CGSize.self) { $0.size } action: { videoAreaSize = $0 }

            Color.clear
                .onGeometryChange(for: CGFloat.self) { $0.safeAreaInsets.bottom } action: { bottomSafeAreaInset = $0 }
                .ignoresSafeArea()

            SubtitleOverlayView(
                cues: playerController.subtitleCues,
                currentTime: playerController.subtitlePosition,
                maxCueDuration: playerController.subtitleMaxCueDuration,
                appearance: settingsManager.playback.subtitleAppearance,
                controlsInset: subtitleControlsInset,
                minimumBottomInset: bottomSafeAreaInset,
                videoSize: playerController.displayVideoSize ?? playerController.sourceVideoSize,
                assRenderer: playerController.assRenderer,
                activeSubtitleCodec: playerController.activeSubtitleCodec,
                videoZoomScale: videoZoomScale,
                samplePreviewText: isShowingSubtitleAppearance ? subtitleAppearanceAvailability.samplePreviewText : nil,
                textTrailingInset: subtitleAppearanceTrailingInset,
            )
            .ignoresSafeArea()
            .opacity(pauseScreen.isPresented ? 0 : 1)

            LiveTVPlayerBackdrop(viewModel: viewModel, hidesBanner: isShowingLiveChannels || areControlsShown)
        }
        .onChange(of: viewModel.media?.metadataRatingKey, initial: true) { _, context in
            playerController.prepareVideoZoom(for: context, persistedMode: settingsManager.playback.videoScaleMode)
        }
    }

    private var playerOverlay: some View {
        let activeMarker = viewModel.activeSkipMarker
        let skipTitle = activeMarker?.skipTitle

        return ZStack {
            Color.clear
                .contentShape(Rectangle())
                .ignoresSafeArea()
                .onGeometryChange(for: CGSize.self) { $0.size } action: { size in
                    tapAreaWidth = size.width
                    tapAreaHeight = size.height
                }
                .onTapGesture { location in
                    guard !isPinchInteractionRecent else { return }
                    pauseScreen.registerInteraction()
                    if isControlsLocked {
                        controlsVisible ? hideControls() : showControls(temporarily: true)
                    } else if isShowingInfoPanel {
                        hideInfoPanel()
                    } else if !handleDoubleTapSeek(at: location) {
                        controlsVisible ? hideControls() : showControls(temporarily: true)
                    }
                }
                .gesture(
                    DragGesture(minimumDistance: 24)
                        .updating($isDragging) { _, isDragging, _ in
                            isDragging = true
                        }
                        .onChanged(handleDragChanged)
                        .onEnded(handleDragEnded),
                    isEnabled: !isControlsLocked && playerController.speedBoost.rate == nil,
                )
                .modifier(PlayerHoldGesture(isEnabled: !isControlsLocked, perform: handleHold(_:)))
                .onChange(of: isDragging) { _, isDragging in
                    // A cancelled drag never reaches onEnded.
                    if !isDragging {
                        dragIntent = nil
                    }
                }
                .simultaneousGesture(
                    MagnifyGesture(minimumScaleDelta: 0.03)
                        .updating($isPinching) { _, isPinching, _ in
                            isPinching = true
                        }
                        .onChanged { value in
                            updateVideoZoom(magnification: value.magnification)
                        }
                        .onEnded { _ in
                            lastPinchInteraction = .now
                            finishVideoZoom()
                        },
                    isEnabled: !isControlsLocked,
                )
                .sensoryFeedback(.impact(weight: .light), trigger: videoZoomFillCrossings)
                .onChange(of: isPinching) { _, isPinching in
                    lastPinchInteraction = .now
                    if isPinching {
                        dragIntent = .other
                        playerController.endSpeedBoost()
                        doubleTapSeek.cancel()
                        pauseScreen.registerInteraction()
                    } else {
                        // A cancelled pinch never reaches onEnded.
                        finishVideoZoom()
                    }
                }

            if viewModel.isBuffering || isRecoveringServerAccess {
                bufferingOverlay
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
            }

            if showsPlaybackStatistics, !isShowingInfoPanel {
                PlaybackStatisticsOverlay(controller: playerController, viewModel: viewModel)
                    .padding(.top, areControlsShown ? 84 : 12)
                    .padding(.bottom, 12)
                    .padding(.horizontal, 20)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    .animation(Motion.animation(Motion.controls, reduceMotion: reduceMotion), value: areControlsShown)
                    .transition(.opacity)
            }

            if controlsVisible || (isControlsLocked && isVoiceOverEnabled), !isShowingInfoPanel,
               !isShowingSubtitleAppearance
            {
                playerControls
                    .transition(.opacity)
            }

            if let activeOffsetBar, !isShowingInfoPanel {
                offsetBar(activeOffsetBar)
            }

            if isShowingSubtitleAppearance, !layoutMode.isTabletop {
                subtitleAppearanceOverlay
            }

            if !controlsVisible, !isControlsLocked, let activeMarker, let skipTitle {
                skipOverlay(marker: activeMarker, title: skipTitle)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
            }

            seekFeedbackOverlay

            levelIndicatorOverlay

            SpeedBoostIndicator(rate: playerController.speedBoost.rate)
                .padding(.top, areControlsShown ? 84 : 24)

            playerFeedbackOverlay(bottomPadding: areControlsShown ? 150 : 32)

            if pauseScreen.isPresented, let media = viewModel.media {
                PauseScreenOverlay(
                    media: media,
                    position: viewModel.position,
                    duration: viewModel.duration,
                    playbackRate: playbackRate,
                    showsEndsAtTime: settingsManager.playback.showEndsAtTime,
                    isLive: viewModel.isLivePlayback,
                )
                .overlay {
                    Color.clear
                        .contentShape(Rectangle())
                        .ignoresSafeArea()
                        .onTapGesture {
                            showControls(temporarily: true)
                        }
                }
                .transition(.opacity)
            }

            promptOverlays

            LiveTVChannelPanelOverlay(
                viewModel: viewModel,
                isPresented: $isShowingLiveChannels,
                onSelectChannel: switchLiveChannel(to:),
            )
        }
        .animation(Motion.animation(Motion.controls, reduceMotion: reduceMotion), value: pauseScreen.isPresented)
        .background {
            if swipesAdjustLevels {
                PlayerSystemLevelsHost(levels: systemLevels)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
                    .onAppear {
                        systemLevels.onVolumeChange = { showLevelIndicator(.volume, level: $0) }
                    }
                    .onDisappear {
                        systemLevels.detach()
                    }
            }
        }
    }

    private var playerControls: some View {
        let activeMarker = viewModel.activeSkipMarker
        let skipTitle = activeMarker?.skipTitle

        return PlayerControlsView(
            media: viewModel.media,
            isPaused: viewModel.isPaused,
            isBuffering: viewModel.isBuffering,
            videoResolution: viewModel.media?.playbackResolutionLabel,
            videoFormatBadge: videoFormatBadge,
            position: timelineBinding,
            duration: viewModel.duration,
            bufferedAhead: viewModel.bufferedAhead,
            bufferBasePosition: viewModel.position,
            playbackRate: playbackRate,
            showsEndsAtTime: settingsManager.playback.showEndsAtTime,
            isScrubbing: isScrubbing,
            onDismiss: { dismissPlayer() },
            tracksMenu: tracksMenuModel,
            tracksMenuActions: tracksMenuActions,
            onShowSettings: showSettings,
            chapters: viewModel.chapters,
            showsChaptersOnTimeline: settingsManager.playback.showChaptersOnTimeline,
            skipSegments: timelineSkipSegments,
            scrubPreview: playerController.scrubPreview,
            onSeekBackward: { jump(by: -seekBackwardInterval) },
            onPlayPause: togglePlayPause,
            onSeekForward: { jump(by: seekForwardInterval) },
            seekBackwardSeconds: settingsManager.playback.seekBackwardSeconds,
            seekForwardSeconds: settingsManager.playback.seekForwardSeconds,
            onScrubbingChanged: handleScrubbing(editing:),
            skipMarkerTitle: skipTitle,
            onSkipMarker: activeMarker.map { marker in
                { skipMarker(to: marker) }
            },
            isLocked: isControlsLocked,
            onToggleLock: toggleControlsLock,
            isSharePlay: sharePlayCoordinator.isInSession,
            showsPictureInPicture: playerController.showsPictureInPictureControl,
            isPictureInPictureEnabled: playerController.isPictureInPictureAvailable
                && !playerController.isPictureInPictureActive
                && !playerController.isPictureInPictureTransitioning,
            onStartPictureInPicture: playerController.startPictureInPicture,
            hasInfoPanel: canShowInfoPanel,
            onShowInfoPanel: showInfoPanel,
            isLive: viewModel.isLivePlayback,
            behindLiveSeconds: playerController.behindLiveSeconds,
            isAtLiveEdge: playerController.isAtLiveEdge,
            lastLiveChannel: viewModel.lastLiveChannel,
            onGoLive: playerController.seekToLiveEdge,
            onShowLiveChannels: {
                hideControls()
                isShowingLiveChannels = true
            },
            onLastLiveChannel: switchToLastLiveChannel,
            liveRecording: viewModel.liveRecordingState,
            onLiveRecordingAction: { liveRecordingRequest = $0 },
            canSwitchPreviousChannel: viewModel.canSwitchToPreviousLiveChannel,
            canSwitchNextChannel: viewModel.canSwitchToNextLiveChannel,
            onPreviousChannel: { switchLiveChannel(by: -1) },
            onNextChannel: { switchLiveChannel(by: 1) },
            sleepTimer: sleepTimer,
        )
    }

    private var areControlsShown: Bool {
        controlsVisible && !isControlsLocked
    }

    private var subtitleAppearanceAvailability: SubtitleAppearanceAvailability {
        playerController.subtitleAppearanceAvailability(burnsSubtitles: viewModel.burnsSubtitles)
    }

    private var usesSideSubtitleAppearancePanel: Bool {
        isLandscape || horizontalSizeClass == .regular
    }

    private var subtitleControlsInset: CGFloat {
        guard !layoutMode.isTabletop else { return 0 }
        if isShowingSubtitleAppearance, !usesSideSubtitleAppearancePanel {
            return PlayerSubtitleAppearancePanel.bottomHeight + 12
        }
        return areControlsShown ? 120 : 0
    }

    private var subtitleAppearanceTrailingInset: CGFloat {
        guard isShowingSubtitleAppearance, usesSideSubtitleAppearancePanel, !layoutMode.isTabletop else { return 0 }
        return PlayerSubtitleAppearancePanel.sideWidth + 16
    }

    private var subtitleAppearancePanel: some View {
        PlayerSubtitleAppearancePanel(
            availability: subtitleAppearanceAvailability,
            onClose: closeSubtitleAppearance,
        )
        .equatable()
    }

    private var subtitleAppearanceOverlay: some View {
        ZStack(alignment: usesSideSubtitleAppearancePanel ? .trailing : .bottom) {
            Color.clear
                .contentShape(Rectangle())
                .ignoresSafeArea()
                .onTapGesture(perform: closeSubtitleAppearance)

            if usesSideSubtitleAppearancePanel {
                subtitleAppearancePanel
                    .frame(width: PlayerSubtitleAppearancePanel.sideWidth)
                    .padding(.vertical, 12)
                    .padding(.trailing, 12)
                    .transition(.move(edge: .trailing).combined(with: .opacity))
            } else {
                subtitleAppearancePanel
                    .frame(height: PlayerSubtitleAppearancePanel.bottomHeight)
                    .ignoresSafeArea(edges: .bottom)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
    }

    @ViewBuilder
    private var seekFeedbackOverlay: some View {
        if let pending = doubleTapSeek.pending {
            SeekFeedbackView(feedback: doubleTapSeekFeedback(for: pending))
                .padding(.horizontal, 32)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: pending.forward ? .trailing : .leading)
                .transition(.opacity)
                .allowsHitTesting(false)
        }
    }

    @ViewBuilder
    private var levelIndicatorOverlay: some View {
        if let levelIndicator {
            PlayerLevelIndicatorView(
                adjustment: levelIndicator.adjustment,
                level: levelIndicator.level,
                isAdjustable: levelIndicator.isAdjustable,
            )
            .padding(.top, areControlsShown ? 84 : 24)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .transition(.opacity)
            .allowsHitTesting(false)
        }
    }

    @ViewBuilder
    private func playerFeedbackOverlay(bottomPadding: CGFloat) -> some View {
        if let feedbackMessage {
            PlayerFeedbackView(message: feedbackMessage, systemImage: feedbackSystemImage)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                .padding(.bottom, bottomPadding)
                .transition(.opacity.combined(with: .scale(scale: 0.96)))
                .allowsHitTesting(false)
        }
    }

    @ViewBuilder
    private var promptOverlays: some View {
        if nextEpisodePresentation.isPresented,
           let services = viewModel.artworkServices
        {
            NextEpisodeOverlay(
                presentation: nextEpisodePresentation,
                services: services,
                onPlay: { nextViewModel in
                    await startPlayback(using: nextViewModel)
                },
                onClose: { dismissPlayer(force: true) },
            )
        }

        if sleepTimer.isPromptPresented {
            SleepTimerPromptOverlay(sleepTimer: sleepTimer)
        }
    }

    /// Over the upright half of a foldable: only feedback, since the controls sit below the fold.
    private var tabletopVideoOverlay: some View {
        ZStack {
            Color.clear
                .contentShape(Rectangle())
                .onGeometryChange(for: Double.self) { $0.size.width } action: { tapAreaWidth = $0 }
                .onTapGesture { location in
                    if isTabletopLocked {
                        showControls(temporarily: true)
                    } else if !handleDoubleTapSeek(at: location) {
                        toggleTabletopControls()
                    }
                }
                .modifier(PlayerHoldGesture(isEnabled: !isTabletopLocked, perform: handleHold(_:)))

            if viewModel.isBuffering || isRecoveringServerAccess {
                bufferingOverlay
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
            }

            seekFeedbackOverlay
            SpeedBoostIndicator(rate: playerController.speedBoost.rate)
                .padding(.top, 24)
            playerFeedbackOverlay(bottomPadding: 32)
        }
    }

    /// The half of a foldable lying flat: black until touched, then tiles, the info panel or the offset bar.
    private var tabletopControls: some View {
        ZStack {
            if isShowingInfoPanel, let media = viewModel.media {
                PlayerInfoPanelView(
                    media: media,
                    services: viewModel.artworkServices,
                    queueItems: viewModel.queueItems,
                    queueCurrentIndex: viewModel.queueCurrentIndex ?? 0,
                    showsQueue: viewModel.hasNavigableQueue && viewModel.artworkServices != nil,
                    chapters: viewModel.chapters,
                    currentPosition: viewModel.position,
                    selectedTab: $infoPanelTab,
                    onSelectQueueItem: selectQueueItem(at:),
                    onSelectChapter: selectChapter(_:),
                    onRestart: restartFromBeginning,
                    onClose: hideInfoPanel,
                    isEmbedded: true,
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                .background(Color.black)
                .transition(.move(edge: .bottom).combined(with: .opacity))
            } else if isShowingSubtitleAppearance {
                Color.black
                subtitleAppearancePanel
                    .padding(12)
                    .transition(.opacity)
            } else if let activeOffsetBar {
                Color.black
                PlayerOffsetBar(
                    controller: playerController,
                    kind: activeOffsetBar,
                    burnsSubtitles: viewModel.burnsSubtitles,
                    onDone: closeOffsetBar,
                )
                .padding(16)
                .transition(.opacity)
            } else {
                tabletopTiles
            }

            promptOverlays
        }
    }

    private var tabletopTiles: some View {
        let activeMarker = viewModel.activeSkipMarker

        return PlayerTabletopControlsView(
            media: viewModel.media,
            isVisible: controlsVisible,
            isLocked: isTabletopLocked,
            isPaused: viewModel.isPaused,
            position: timelineBinding,
            duration: viewModel.duration,
            bufferedAhead: viewModel.bufferedAhead,
            bufferBasePosition: viewModel.position,
            playbackRate: playbackRate,
            showsEndsAtTime: settingsManager.playback.showEndsAtTime,
            chapters: viewModel.chapters,
            showsChaptersOnTimeline: settingsManager.playback.showChaptersOnTimeline,
            skipSegments: timelineSkipSegments,
            scrubPreview: playerController.scrubPreview,
            seekBackwardSeconds: settingsManager.playback.seekBackwardSeconds,
            seekForwardSeconds: settingsManager.playback.seekForwardSeconds,
            skipMarkerTitle: activeMarker?.skipTitle,
            isSharePlay: sharePlayCoordinator.isInSession,
            sleepTimer: sleepTimer,
            showsPictureInPicture: playerController.showsPictureInPictureControl,
            isPictureInPictureEnabled: playerController.isPictureInPictureAvailable
                && !playerController.isPictureInPictureActive
                && !playerController.isPictureInPictureTransitioning,
            tracksMenu: tracksMenuModel,
            tracksMenuActions: tracksMenuActions,
            canShowInfo: canShowInfoPanel,
            canPlayNext: nextQueueIndex != nil,
            isLive: viewModel.isLivePlayback,
            behindLiveSeconds: playerController.behindLiveSeconds,
            isAtLiveEdge: playerController.isAtLiveEdge,
            canSwitchPreviousChannel: viewModel.canSwitchToPreviousLiveChannel,
            canSwitchNextChannel: viewModel.canSwitchToNextLiveChannel,
            actions: PlayerTabletopActions(
                onTapBackground: toggleTabletopControls,
                onInteraction: { showControls(temporarily: true) },
                onDismiss: { dismissPlayer() },
                onShowInfo: showInfoPanel,
                onShowSettings: showSettings,
                onStartPictureInPicture: playerController.startPictureInPicture,
                onToggleLock: toggleTabletopLock,
                onPlayNext: {
                    if let nextQueueIndex {
                        selectQueueItem(at: nextQueueIndex)
                    }
                },
                onSeekBackward: { jump(by: -seekBackwardInterval) },
                onPlayPause: togglePlayPause,
                onSeekForward: { jump(by: seekForwardInterval) },
                onScrubbingChanged: handleScrubbing(editing:),
                onSkipMarker: {
                    if let activeMarker {
                        skipMarker(to: activeMarker)
                    }
                },
                onGoLive: playerController.seekToLiveEdge,
                onPreviousChannel: { switchLiveChannel(by: -1) },
                onNextChannel: { switchLiveChannel(by: 1) },
            ),
        )
        .animation(Motion.animation(Motion.controls, reduceMotion: reduceMotion), value: isTabletopLocked)
    }

    private var nextQueueIndex: Int? {
        guard viewModel.hasNavigableQueue,
              let currentIndex = viewModel.queueCurrentIndex,
              viewModel.queueItems.indices.contains(currentIndex + 1)
        else { return nil }
        return currentIndex + 1
    }

    private func toggleTabletopControls() {
        controlsVisible ? hideControls() : showControls(temporarily: true)
    }

    private func toggleTabletopLock() {
        isTabletopLocked.toggle()
        if isTabletopLocked {
            hideControls()
        }
    }

    private func offsetBar(_ kind: PlaybackOffsetKind) -> some View {
        let alignment = PlayerOffsetBar.alignment(for: settingsManager.playback.subtitleVerticalPosition)
        let edge: Edge.Set = alignment == .top ? .top : .bottom
        // Clears the header (top) or the transport controls (bottom) while they are shown.
        let inset: CGFloat = controlsVisible ? (alignment == .top ? 64 : 190) : 12
        return PlayerOffsetBar(
            controller: playerController,
            kind: kind,
            burnsSubtitles: viewModel.burnsSubtitles,
            onDone: closeOffsetBar,
        )
        .padding(.horizontal, 16)
        .padding(edge, inset)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: alignment)
        .transition(.opacity)
    }

    @ViewBuilder
    private var infoPanelOverlay: some View {
        if isShowingInfoPanel, let media = viewModel.media {
            GeometryReader { proxy in
                PlayerInfoPanelView(
                    media: media,
                    services: viewModel.artworkServices,
                    queueItems: viewModel.queueItems,
                    queueCurrentIndex: viewModel.queueCurrentIndex ?? 0,
                    showsQueue: viewModel.hasNavigableQueue && viewModel.artworkServices != nil,
                    chapters: viewModel.chapters,
                    currentPosition: viewModel.position,
                    selectedTab: $infoPanelTab,
                    onSelectQueueItem: selectQueueItem(at:),
                    onSelectChapter: selectChapter(_:),
                    onRestart: restartFromBeginning,
                    onClose: hideInfoPanel,
                )
                // Keeps at least the upper part of the video visible.
                .frame(maxHeight: proxy.size.height * 0.6, alignment: .bottom)
                .frame(maxHeight: .infinity, alignment: .bottom)
            }
            .transition(.move(edge: .bottom).combined(with: .opacity))
        }
    }

    private var bufferingOverlay: some View {
        HStack(spacing: 8) {
            ProgressView()
                .progressViewStyle(.circular)
                .tint(.white)

            Text("player.status.buffering")
                .font(.facts.weight(.semibold))
                .foregroundStyle(.textPrimary)
                .videoTextShadow()
        }
        .padding(.bottom, 20)
    }

    private var tracksMenuModel: PlayerTracksMenuModel {
        PlayerTracksMenuModel(
            audioTracks: settingsAudioTracks,
            subtitleTracks: settingsSubtitleTracks,
            selectedAudioTrackID: selectedAudioTrackID,
            selectedSubtitleTrackID: selectedSubtitleTrackID,
            nightMode: settingsManager.playback.nightMode,
            dialogueBoost: settingsManager.playback.dialogueBoost,
            isAudioShapingAvailable: playerController.isAudioShapingAvailable,
            canSearchSubtitles: viewModel.canSearchSubtitles,
            canResetTrackSelections: viewModel.canResetRememberedTrackSelections,
            syncItems: playerController.offsetMenuItems(burnsSubtitles: viewModel.burnsSubtitles),
            subtitleAppearance: subtitleAppearanceAvailability,
        )
    }

    private var tracksMenuActions: PlayerTracksMenuActions {
        PlayerTracksMenuActions(
            onPresentationChanged: setTracksMenuPresented(_:),
            onSelectAudio: selectAudioTrack(_:),
            onSelectSubtitle: selectSubtitleTrack(_:),
            onSetNightMode: setNightMode(_:),
            onSelectDialogueBoost: selectDialogueBoost(_:),
            onSearchSubtitles: showSubtitleSearch,
            onResetTrackSelections: { viewModel.resetRememberedTrackSelections() },
            onSelectSync: openOffsetBar(_:),
            onShowSubtitleAppearance: showSubtitleAppearance,
        )
    }

    private var playbackSettingsSheet: some View {
        PlaybackSettingsView(
            playbackRate: playbackRate,
            quality: viewModel.selectedQuality,
            showsQualitySelection: !viewModel.isLocalPlayback,
            versions: viewModel.versionOptions,
            onSelectVersion: { selectVersion($0) },
            onSelectPlaybackRate: selectPlaybackRate(_:),
            onSelectQuality: { selectQuality($0) },
            videoZoom: playerController.videoZoom,
            videoFillScale: videoFillScale,
            onSelectVideoScaleMode: selectVideoScaleMode(_:),
            sleepTimer: sleepTimer,
            sleepTimerModes: SleepTimerMode.available(
                isLive: viewModel.isLivePlayback,
                hasChapters: viewModel.hasNavigableChapters,
            ),
            sleepTimerMediaKind: viewModel.media?.type,
            isSleepTimerAvailable: !sharePlayCoordinator.isInSession,
            onSelectSleepTimer: selectSleepTimer(_:),
            showsPlaybackStatistics: $showsPlaybackStatistics,
            onClose: { sheetPresentation.item = nil },
        )
    }

    @ViewBuilder
    private var subtitleSearchSheet: some View {
        if let services = viewModel.subtitleSearchServices {
            SubtitleSearchView(
                itemID: viewModel.currentRatingKey,
                titlePlaceholder: viewModel.subtitleSearchTitlePlaceholder,
                services: services,
                onAttached: handleAttachedSubtitle(_:),
            )
        }
    }

    private var canShowInfoPanel: Bool {
        viewModel.media != nil && !viewModel.isLivePlayback
    }

    private var timelineBinding: Binding<Double> {
        Binding(
            get: { timelinePosition },
            set: { timelinePosition = $0 },
        )
    }

    private func togglePlayPause() {
        playerController.togglePlayback()
        showControls(temporarily: true)
    }

    private func setTracksMenuPresented(_ isPresented: Bool) {
        guard isTracksMenuPresented != isPresented else { return }
        isTracksMenuPresented = isPresented

        if isPresented {
            refreshTracks()
            hideControlsWorkItem?.cancel()
        } else if sheetPresentation.item == nil, !isShowingSubtitleAppearance {
            showControls(temporarily: true)
        }
    }

    /// Hides the controls, since they raise the subtitles and would misrepresent their position.
    private func showSubtitleAppearance() {
        hideControlsWorkItem?.cancel()
        withAnimation(Motion.animation(Motion.panel, reduceMotion: reduceMotion)) {
            isShowingSubtitleAppearance = true
            controlsVisible = false
        }
    }

    private func closeSubtitleAppearance() {
        withAnimation(Motion.animation(Motion.panel, reduceMotion: reduceMotion)) {
            isShowingSubtitleAppearance = false
        }
        showControls(temporarily: true)
    }

    private func showSubtitleSearch() {
        sheetPresentation.item = .subtitleSearch
        hideControlsWorkItem?.cancel()
    }

    private func showSettings() {
        sheetPresentation.item = .settings
        hideControlsWorkItem?.cancel()
    }

    private func openOffsetBar(_ kind: PlaybackOffsetKind) {
        sheetPresentation.item = nil
        hideControlsWorkItem?.cancel()
        withAnimation(Motion.animation(Motion.panel, reduceMotion: reduceMotion)) {
            activeOffsetBar = kind
            controlsVisible = true
        }
    }

    private func closeOffsetBar() {
        playerController.commitAudioDelay()
        withAnimation(Motion.animation(Motion.panel, reduceMotion: reduceMotion)) {
            activeOffsetBar = nil
        }
        showControls(temporarily: true)
    }

    private func showInfoPanel() {
        guard canShowInfoPanel, !isShowingInfoPanel else { return }
        hideControlsWorkItem?.cancel()
        infoPanelTab = .info
        withAnimation(Motion.animation(Motion.panel, reduceMotion: reduceMotion)) {
            isShowingInfoPanel = true
        }
    }

    private func hideInfoPanel() {
        guard isShowingInfoPanel else { return }
        withAnimation(Motion.animation(Motion.panel, reduceMotion: reduceMotion)) {
            isShowingInfoPanel = false
        }
        showControls(temporarily: true)
    }

    private func selectQueueItem(at index: Int) {
        guard let currentIndex = viewModel.queueCurrentIndex,
              index != currentIndex
        else {
            hideInfoPanel()
            return
        }

        guard let nextViewModel = viewModel.makePlayerViewModel(
            at: index,
            shouldResumeFromOffset: true,
        ) else { return }

        hideInfoPanel()
        Task {
            await startPlayback(using: nextViewModel)
        }
    }

    private func restartFromBeginning() {
        playerController.seek(to: 0)
        viewModel.position = 0
        timelinePosition = 0
        if playerController.isPaused {
            playerController.resume()
        }
        hideInfoPanel()
    }

    private func selectChapter(_ chapter: MediaChapter) {
        playerController.seek(to: chapter.startTime)
        viewModel.position = chapter.startTime
        timelinePosition = chapter.startTime
        hideInfoPanel()
    }

    private var isPinchInteractionRecent: Bool {
        if isPinching {
            return true
        }
        guard let lastPinchInteraction else { return false }
        return ContinuousClock.now - lastPinchInteraction < .milliseconds(250)
    }

    private var videoFillScale: Double {
        VideoZoom.fillScale(
            video: playerController.displayVideoSize ?? playerController.sourceVideoSize,
            container: videoAreaSize,
        )
    }

    /// The zoom only applies in landscape, where the picture can fill the screen.
    private var videoZoomScale: Double {
        isLandscape ? playerController.videoZoom.scale(fillScale: videoFillScale) : 1
    }

    private func updateVideoZoom(magnification: CGFloat) {
        guard isLandscape else { return }
        let fillScale = videoFillScale
        let previousScale = videoZoomScale
        let startScale = pinchStartZoomScale ?? previousScale
        pinchStartZoomScale = startScale
        let scale = min(max(startScale * magnification, 1), VideoZoom.maximumScale(fillScale: fillScale))
        if fillScale > 1.01, (previousScale < fillScale) != (scale < fillScale) {
            videoZoomFillCrossings += 1
        }
        playerController.setVideoZoom(.custom(scale))
        let zoom = VideoZoom.snapped(scale: scale, fillScale: fillScale)
        showFeedbackMessage(zoom.feedbackTitle(fillScale: fillScale), systemImage: zoom.feedbackSystemImage)
    }

    private func finishVideoZoom() {
        guard pinchStartZoomScale != nil else { return }
        pinchStartZoomScale = nil
        let fillScale = videoFillScale
        let zoom = VideoZoom.snapped(scale: videoZoomScale, fillScale: fillScale)
        withAnimation(Motion.animation(Motion.focus, reduceMotion: reduceMotion)) {
            playerController.setVideoZoom(zoom)
        }
        if let mode = zoom.persistedMode {
            settingsManager.setVideoScaleMode(mode)
        }
        showFeedbackMessage(zoom.feedbackTitle(fillScale: fillScale), systemImage: zoom.feedbackSystemImage)
    }

    private func selectVideoScaleMode(_ mode: PlayerVideoScaleMode) {
        settingsManager.setVideoScaleMode(mode)
        playerController.setVideoZoom(VideoZoom(mode))
    }

    /// The inner display of a foldable ignores the supported interface orientations, so the orientation only locks
    /// while the hinge is closed.
    private var canLockOrientation: Bool {
        hinge == .closed || hinge == .unavailable
    }

    private func rotateAutomaticallyIfNeeded() {
        guard !didConsiderAutomaticRotation, UIDevice.current.userInterfaceIdiom == .phone,
              scenePhase == .active, !playerController.isPictureInPictureActive,
              let size = playerController.displayVideoSize, size.width > 0, size.height > 0,
              let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene })
                  .first(where: { $0.activationState == .foregroundActive && $0.windows.contains(where: \.isKeyWindow)
                  })
        else { return }

        didConsiderAutomaticRotation = true
        guard settingsManager.playback.autoRotateVideo, !isControlsLocked,
              AppDelegate.orientationLock == .all,
              size.width > size.height, scene.effectiveGeometry.interfaceOrientation.isPortrait
        else { return }

        scene.requestGeometryUpdate(.iOS(interfaceOrientations: .landscape)) { error in
            Task { @MainActor in ErrorReporter.capture(error) }
        }
    }

    /// The rotation is a one-time request, so the Home Screen leaves the app in portrait. A player that left the
    /// foreground in landscape is considered again on return; one the user turned to portrait stays in portrait.
    /// The orientation is read before the background, where iOS can rotate the scene for its snapshots.
    private func prepareAutomaticRotation(from oldPhase: ScenePhase, to newPhase: ScenePhase) {
        if oldPhase == .active {
            wasLandscapeWhenLeavingForeground = isLandscape
        }
        switch newPhase {
        case .background:
            restoresAutomaticRotationOnReturn = wasLandscapeWhenLeavingForeground
        case .active:
            if restoresAutomaticRotationOnReturn {
                didConsiderAutomaticRotation = false
            }
            restoresAutomaticRotationOnReturn = false
        case .inactive:
            break
        @unknown default:
            break
        }
    }

    private func toggleControlsLock() {
        isControlsLocked ? unlockControls() : lockControls()
    }

    private func lockControls() {
        doubleTapSeek.commit()
        didConsiderAutomaticRotation = true
        activeOffsetBar = nil
        isControlsLocked = true
        hideControls()
        showFeedbackMessage(String(localized: "player.controls.touchLock.lockedFeedback"), systemImage: "lock.fill")
    }

    private func unlockControls() {
        isControlsLocked = false
        showControls(temporarily: true)
    }

    private func refreshTracks() {
        Task {
            let tracks = viewModel.isTranscoding
                ? viewModel.sourcePlayerTracks()
                : playerController.trackList()

            let audio = tracks.filter { $0.type == .audio }
            let subtitles = tracks.filter { $0.type == .subtitle }

            await MainActor.run {
                audioTracks = audio
                subtitleTracks = subtitles

                settingsAudioTracks = audio.map {
                    PlaybackSettingsTrack(
                        track: $0,
                        metadata: viewModel.trackMetadata(forID: $0.providerStreamID),
                    )
                }

                settingsSubtitleTracks = subtitles.map {
                    PlaybackSettingsTrack(
                        track: $0,
                        metadata: viewModel.trackMetadata(forID: $0.providerStreamID),
                    )
                }

                if shouldRestoreTracksAfterLoad {
                    let audioID = pendingRecoveryAudioProviderStreamID.flatMap { providerStreamID in
                        audio.first { $0.providerStreamID == providerStreamID }?.id
                    } ?? pendingRecoveryAudioTrackID
                    let subtitleID = pendingRecoverySubtitleProviderStreamID.flatMap { providerStreamID in
                        subtitles.first { $0.providerStreamID == providerStreamID }?.id
                    } ?? pendingRecoverySubtitleTrackID
                    selectedAudioTrackID = audioID
                    selectedSubtitleTrackID = subtitleID
                    playerController.selectAudioTrack(id: audioID)
                    playerController.selectSubtitleTrack(
                        id: subtitleID,
                        styledASSSubtitles: settingsManager.playback.styledASSSubtitles,
                    )
                    pendingRecoveryAudioProviderStreamID = nil
                    pendingRecoverySubtitleProviderStreamID = nil
                    pendingRecoveryAudioTrackID = nil
                    pendingRecoverySubtitleTrackID = nil
                    shouldRestoreTracksAfterLoad = false
                } else {
                    applyPreferredTracksIfNeeded(audioTracks: audio, subtitleTracks: subtitles)

                    if selectedAudioTrackID == nil,
                       let activeAudio = audio.first(where: { $0.isSelected })?.id ?? audioTracks.first?.id
                    {
                        selectedAudioTrackID = activeAudio
                    }

                    if viewModel.preferredSubtitleSelectionIsOff {
                        selectedSubtitleTrackID = nil
                        playerController.selectSubtitleTrack(
                            id: nil,
                            styledASSSubtitles: settingsManager.playback.styledASSSubtitles,
                        )
                    } else if selectedSubtitleTrackID == nil,
                              let activeSubtitle = subtitles.first(where: { $0.isSelected })?.id
                    {
                        selectedSubtitleTrackID = activeSubtitle
                    }
                }
            }
        }
    }

    private func selectAudioTrack(_ id: Int?) {
        selectedAudioTrackID = id

        guard
            let id,
            let track = audioTracks.first(where: { $0.id == id })
        else {
            return
        }

        Task {
            await viewModel.persistStreamSelection(for: track)
            if viewModel.isTranscoding {
                selectQuality(viewModel.selectedQuality, force: true)
            } else {
                playerController.selectAudioTrack(id: id)
            }
        }
    }

    private func setNightMode(_ enabled: Bool) {
        settingsManager.setNightMode(enabled)
        playerController.setAudioShaping(settingsManager.playback.audioShaping)
    }

    private func selectDialogueBoost(_ boost: DialogueBoost) {
        settingsManager.setDialogueBoost(boost)
        playerController.setAudioShaping(settingsManager.playback.audioShaping)
    }

    private func selectSubtitleTrack(_ id: Int?) {
        if id != selectedSubtitleTrackID {
            playerController.setSubtitleDelay(milliseconds: 0)
        }
        selectedSubtitleTrackID = id
        Task {
            let track = id.flatMap { selectedID in
                subtitleTracks.first(where: { $0.id == selectedID })
            }
            await viewModel.persistSubtitleStreamSelection(for: track)
            if viewModel.isTranscoding {
                selectQuality(viewModel.selectedQuality, force: true)
            } else {
                playerController.selectSubtitleTrack(
                    id: id,
                    styledASSSubtitles: settingsManager.playback.styledASSSubtitles,
                )
            }
        }
    }

    private func selectPlaybackRate(_ rate: Float) {
        playbackRate = rate
        playerController.setPlaybackRate(rate)
        showControls(temporarily: true)
    }

    private func handleHold(_ isHolding: Bool) {
        guard isHolding else {
            playerController.endSpeedBoost()
            return
        }
        guard !isPinchInteractionRecent, !isShowingInfoPanel else { return }
        playerController.beginSpeedBoost(
            at: settingsManager.playback.holdToSpeedRate,
            isLive: viewModel.isLivePlayback,
            isSharePlay: sharePlayCoordinator.isInSession,
        )
    }

    private func configureSleepTimer() {
        sleepTimer.pausePlayback = {
            nextEpisodePresentation.cancelCountdown()
            wasPlayingBeforeBackground = false
            playerController.pause()
        }
        sleepTimer.isPlaybackActive = {
            !playerController.isPaused
                && !nextEpisodePresentation.isPresented
                && !needsPlaybackReloadAfterBackground
        }
        sleepTimer.setVolumeAttenuation = { playerController.setVolumeAttenuation($0) }
        sleepTimer.onBoundaryPause = {
            showFeedbackMessage(String(localized: "player.sleepTimer.pausedFeedback"), duration: 5)
        }
        if !sharePlayCoordinator.isInSession {
            sleepTimer.applyDefault(settingsManager.playback.defaultSleepTimer, isLive: viewModel.isLivePlayback)
        }
    }

    private func selectSleepTimer(_ mode: SleepTimerMode?) {
        guard let mode else {
            sleepTimer.cancel()
            return
        }
        sleepTimer.start(mode)
        sheetPresentation.item = nil
        showFeedbackMessage(
            String(localized: "player.sleepTimer.confirmation \(mode.title(for: viewModel.media?.type))"),
        )
    }

    private func selectQuality(_ quality: TranscodeQualityPreset, force: Bool = false) {
        guard force || quality != viewModel.selectedQuality else { return }
        let position = max(playerController.position, viewModel.position)
        let wasPaused = playerController.isPaused
        sheetPresentation.item = nil
        isShowingSubtitleAppearance = false
        Task {
            do {
                let url = try await viewModel.changeQuality(to: quality, force: force)
                activePlaybackURL = nil
                startPlayback(
                    url: url,
                    startPosition: position,
                    resetTrackSelection: true,
                    shouldResumeAfterLoad: !wasPaused,
                    shouldPauseAfterLoad: wasPaused,
                )
                qualityNoticeMessage = viewModel.qualityFallbackMessage
            } catch {
                guard !Task.isCancelled, !error.isCancellation else { return }
                ErrorReporter.capture(error)
                qualityNoticeMessage = error.localizedDescription
            }
        }
    }

    private func openPart(at target: TimeInterval) {
        let wasPaused = playerController.isPaused
        Task {
            do {
                guard let result = try await viewModel.openPart(containing: target) else { return }
                activePlaybackURL = nil
                startPlayback(
                    url: result.url,
                    startPosition: result.position,
                    resetTrackSelection: true,
                    shouldResumeAfterLoad: !wasPaused,
                    shouldPauseAfterLoad: wasPaused,
                )
            } catch {
                guard !Task.isCancelled, !error.isCancellation else { return }
                ErrorReporter.capture(error)
                playerController.cancelPartChange()
                qualityNoticeMessage = error.localizedDescription
            }
        }
    }

    private func selectVersion(_ versionID: String) {
        guard versionID != viewModel.currentVersionID else { return }
        let position = max(playerController.position, viewModel.position)
        let wasPaused = playerController.isPaused
        sheetPresentation.item = nil
        Task {
            do {
                let result = try await viewModel.changeVersion(to: versionID, from: position)
                activePlaybackURL = nil
                startPlayback(
                    url: result.url,
                    startPosition: result.position,
                    resetTrackSelection: true,
                    shouldResumeAfterLoad: !wasPaused,
                    shouldPauseAfterLoad: wasPaused,
                )
                qualityNoticeMessage = viewModel.qualityFallbackMessage
            } catch {
                guard !Task.isCancelled, !error.isCancellation else { return }
                ErrorReporter.capture(error)
                qualityNoticeMessage = error.localizedDescription
            }
        }
    }

    private func activateExternalSubtitle(_ subtitle: PlayerExternalSubtitle) throws {
        let id = try playerController.registerExternalSubtitleIfNeeded(
            subtitle,
            styledASSSubtitles: settingsManager.playback.styledASSSubtitles,
        )
        playerController.setSubtitleDelay(milliseconds: 0)
        selectedSubtitleTrackID = id
        refreshTracks()
    }

    private func searchMissingSubtitle() async {
        guard automaticSubtitleSearchKey != nil, !sharePlayCoordinator.isInSession else { return }
        let searchingViewModel = viewModel
        guard let outcome = await searchingViewModel.searchMissingSubtitle(settings: settingsManager.playback),
              searchingViewModel === viewModel,
              !Task.isCancelled
        else { return }

        if case let .attached(subtitle, language) = outcome {
            do {
                try activateExternalSubtitle(subtitle)
            } catch {
                ErrorReporter.capture(error)
                automaticSubtitleToast = AutomaticSubtitleSearchOutcome.failed(language: language).toast
                return
            }
        }
        automaticSubtitleToast = outcome.toast
    }

    private func handleAttachedSubtitle(_: RemoteSubtitleResult) async {
        do {
            let subtitle = try await viewModel.refreshMetadataAfterSubtitleAttachment()
            try activateExternalSubtitle(subtitle)
        } catch {
            guard !Task.isCancelled, !error.isCancellation else { return }
            ErrorReporter.capture(error)
            subtitleSearchErrorMessage = error.localizedDescription
            showingSubtitleSearchError = true
        }
    }

    private func jump(by seconds: Double) {
        playerController.seek(by: seconds)
        showControls(temporarily: true)
    }

    /// VoiceOver already claims double taps to activate elements.
    private func handleDoubleTapSeek(at location: CGPoint) -> Bool {
        guard settingsManager.playback.doubleTapToSeek, !isVoiceOverEnabled else { return false }
        let zone = DoubleTapSeekZone(x: location.x, width: tapAreaWidth)
        guard doubleTapSeek.registerTap(in: zone) else { return false }
        showControls(temporarily: true)
        return true
    }

    /// VoiceOver claims swipes to move between elements.
    private var swipesAdjustLevels: Bool {
        settingsManager.playback.swipeForBrightnessAndVolume && !isVoiceOverEnabled
    }

    private func handleDragChanged(_ value: DragGesture.Value) {
        if isPinchInteractionRecent {
            dragIntent = .other
            return
        }
        if dragIntent == nil {
            dragIntent = beginDrag(value)
        }
        if dragIntent == .lockedVolume, let volume = systemLevels.volume {
            showLevelIndicator(.volume, level: volume, isAdjustable: false)
        }
        guard case let .adjust(adjustment, startLevel) = dragIntent else { return }
        let level = VerticalSwipeAdjustment.level(
            from: startLevel,
            translation: value.translation.height,
            height: tapAreaHeight,
        )
        switch adjustment {
        case .brightness:
            systemLevels.setBrightness(level)
        case .volume:
            systemLevels.setVolume(level)
        }
        showLevelIndicator(adjustment, level: level)
    }

    private func swipeAdjustment(for value: DragGesture.Value) -> (VerticalSwipeAdjustment, startLevel: Double)? {
        guard swipesAdjustLevels, !isShowingInfoPanel, !isShowingSubtitleAppearance, activeOffsetBar == nil,
              let adjustment = VerticalSwipeAdjustment(
                  start: value.startLocation,
                  translation: value.translation,
                  area: CGSize(width: tapAreaWidth, height: tapAreaHeight),
              )
        else { return nil }
        let startLevel: Double? = switch adjustment {
        case .brightness: systemLevels.brightness
        case .volume: systemLevels.volume
        }
        return startLevel.map { (adjustment, $0) }
    }

    private func beginDrag(_ value: DragGesture.Value) -> PlayerDragIntent {
        guard let (adjustment, startLevel) = swipeAdjustment(for: value) else { return .other }
        doubleTapSeek.cancel()
        pauseScreen.registerInteraction()
        if adjustment == .volume, !systemLevels.canSetVolume {
            return .lockedVolume
        }
        return .adjust(adjustment, startLevel: startLevel)
    }

    private func handleDragEnded(_ value: DragGesture.Value) {
        let intent = dragIntent
        dragIntent = nil
        // The drag state may already be reset when the gesture ends, so a swipe that adjusted a level is
        // recognized again from its start.
        let adjustedLevel = if let intent {
            intent != .other
        } else {
            swipeAdjustment(for: value) != nil
        }
        guard !adjustedLevel, !isPinchInteractionRecent else { return }
        let translation = value.translation
        if translation.height < -60, abs(translation.height) > abs(translation.width) {
            showInfoPanel()
        }
    }

    private func showLevelIndicator(
        _ adjustment: VerticalSwipeAdjustment,
        level: Double,
        isAdjustable: Bool = true,
    ) {
        levelIndicatorWorkItem?.cancel()
        if levelIndicator?.adjustment != adjustment {
            withAnimation(Motion.animation(Motion.crossfade, reduceMotion: reduceMotion)) {
                levelIndicator = PlayerLevelIndicator(
                    adjustment: adjustment,
                    level: level,
                    isAdjustable: isAdjustable,
                )
            }
        } else {
            levelIndicator?.level = level
            levelIndicator?.isAdjustable = isAdjustable
        }

        let workItem = DispatchWorkItem {
            withAnimation(Motion.animation(Motion.crossfade, reduceMotion: reduceMotion)) {
                levelIndicator = nil
            }
        }
        levelIndicatorWorkItem = workItem
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2, execute: workItem)
    }

    private func doubleTapSeekOffset(for pending: DoubleTapSeek.Pending) -> Double {
        Double(pending.steps) * (pending.forward ? seekForwardInterval : -seekBackwardInterval)
    }

    private func doubleTapSeekFeedback(for pending: DoubleTapSeek.Pending) -> SeekFeedback {
        let start = viewModel.position
        var target = max(0, start + doubleTapSeekOffset(for: pending))
        if let duration = viewModel.duration, !viewModel.isLivePlayback {
            target = min(target, duration)
        }
        return SeekFeedback(forward: pending.forward, start: start, target: target)
    }

    private func commitDoubleTapSeek(_ pending: DoubleTapSeek.Pending) {
        jump(by: doubleTapSeekOffset(for: pending))
    }

    private func applyResumeOffsetIfNeeded() {
        guard !sharePlayCoordinator.isInSession, viewModel.shouldResumeFromOffset, !appliedResumeOffset,
              let offset = viewModel.resumePosition, offset > 0 else { return }
        appliedResumeOffset = true
        playerController.seek(to: offset)
    }

    private func handleMediaLoaded() {
        guard awaitingMediaLoad else { return }
        awaitingMediaLoad = false
        viewModel.confirmLiveChannelSwitch()
        refreshTracks()
        automaticSubtitleSearchKey = viewModel.currentRatingKey
        if sharePlayCoordinator.isInSession {
            sharePlayCoordinator.playerDidLoad(ratingKey: viewModel.currentRatingKey)
        }
        applyResumeOffsetIfNeeded()
        if shouldPauseAfterMediaLoad {
            shouldPauseAfterMediaLoad = false
            shouldResumeAfterMediaLoad = false
            playerController.pause()
        } else if shouldResumeAfterMediaLoad {
            shouldResumeAfterMediaLoad = false
            playerController.resume()
        }
        #if DEBUG
            if DemoMode.isEnabled {
                showControls(temporarily: false)
            }
        #endif
    }

    private func dismissPlayer(force: Bool = false) {
        hideControlsWorkItem?.cancel()
        if sharePlayCoordinator.isInSession, !force {
            isShowingSharePlayExitPrompt = true
        } else {
            dismiss()
        }
    }

    private func handleScrubbing(editing: Bool) {
        isScrubbing = editing

        if editing {
            timelinePosition = viewModel.position
            playerController.beginScrubPreviewing(at: timelinePosition)
            hideControlsWorkItem?.cancel()
            withAnimation(Motion.animation(Motion.controls, reduceMotion: reduceMotion)) {
                controlsVisible = true
            }
        } else {
            playerController.endScrubPreviewing()
            playerController.seek(to: timelinePosition)
            viewModel.position = timelinePosition
            scheduleControlsHide()
        }
    }

    private func startPlaybackIfNeeded(url: URL?) {
        guard let url, activePlaybackURL != url else { return }

        let startPosition = sharePlayCoordinator.activity?.initialPosition
            ?? (viewModel.shouldResumeFromOffset ? viewModel.resumePosition : nil)
        startPlayback(url: url, startPosition: startPosition, resetTrackSelection: true)
    }

    private func startPlayback(
        url: URL,
        startPosition: Double?,
        resetTrackSelection: Bool,
        shouldResumeAfterLoad: Bool = false,
        shouldPauseAfterLoad: Bool = false,
    ) {
        activePlaybackURL = url
        if resetTrackSelection {
            appliedPreferredAudio = false
            appliedPreferredSubtitle = false
            selectedAudioTrackID = nil
            selectedSubtitleTrackID = nil
            pendingRecoveryAudioProviderStreamID = nil
            pendingRecoverySubtitleProviderStreamID = nil
            pendingRecoveryAudioTrackID = nil
            pendingRecoverySubtitleTrackID = nil
            shouldRestoreTracksAfterLoad = false
        }
        appliedResumeOffset = startPosition != nil
        awaitingMediaLoad = true
        let preferredAudioTrackID: Int? = if !resetTrackSelection, shouldRestoreTracksAfterLoad,
                                             !viewModel.isTranscoding
        {
            pendingRecoveryAudioProviderStreamID.flatMap {
                viewModel.ffIndex(forProviderStreamID: $0)
            } ?? pendingRecoveryAudioTrackID ?? viewModel.preferredAudioStreamFFIndex
        } else {
            viewModel.preferredAudioStreamFFIndex
        }
        playerController.load(
            url: url,
            httpHeaders: viewModel.playbackHTTPHeaders,
            startPosition: startPosition,
            preferredAudioTrackID: preferredAudioTrackID,
            losslessAudio: settingsManager.playback.losslessAudio,
            readAhead: settingsManager.playback.readAhead,
            spatialAudioLayout: settingsManager.playback.spatialAudioLayout,
            styledASSSubtitles: settingsManager.playback.styledASSSubtitles,
            mediaIdentifier: viewModel.media?.id ?? url.lastPathComponent,
            providerStreamIDsByFFIndex: viewModel.providerStreamIDsByFFIndex(),
            externalSubtitles: viewModel.externalSubtitleTracks(),
            scrubThumbnailSource: viewModel.scrubThumbnailSource,
            partTimeline: viewModel.partTimeline,
            showsScrubThumbnailPreviews: settingsManager.playback.showScrubThumbnailPreviews,
            generatesMissingScrubThumbnailPreviews:
            settingsManager.playback.generateMissingScrubThumbnailPreviews,
            showsSubtitlesOnSkipBack: settingsManager.playback.showSubtitlesOnSkipBack
                && !viewModel.isTranscoding,
            live: viewModel.liveLoadOptions(routesAudioToAirPlay: LiveLoadOptions.routesAudioToAirPlay),
            audioDelayMilliseconds: settingsManager.playback.audioDelayMilliseconds,
            audioShaping: settingsManager.playback.audioShaping,
            autoplay: !sharePlayCoordinator.isInSession,
            nowPlaying: viewModel.nowPlayingItem(settings: settingsManager.playback),
        )
        playerController.setPlaybackRate(playbackRate)
        shouldResumeAfterMediaLoad = shouldResumeAfterLoad
        shouldPauseAfterMediaLoad = shouldPauseAfterLoad
        showControls(temporarily: true)
    }

    private func fallBackToServerTranscode(after error: Error) {
        LiveTVErrorReporting.capture(error, route: viewModel.liveRoute)
        Task {
            do {
                guard let url = try await viewModel.fallBackToServerTranscode() else {
                    showPlaybackError(String(localized: "livetv.playback.error"))
                    return
                }
                playerController.stop()
                startPlayback(url: url, startPosition: nil, resetTrackSelection: true)
            } catch {
                guard !Task.isCancelled, !error.isCancellation else { return }
                LiveTVErrorReporting.capture(error)
                showPlaybackError(String(localized: "livetv.playback.error"))
            }
        }
    }

    private func switchLiveChannel(by offset: Int) {
        performLiveSwitch { try await viewModel.switchLiveChannel(by: offset) }
    }

    private func switchLiveChannel(to index: Int) {
        performLiveSwitch { try await viewModel.switchLiveChannel(to: index) }
    }

    private func switchToLastLiveChannel() {
        performLiveSwitch { try await viewModel.switchToLastLiveChannel() }
    }

    private func performLiveSwitch(_ switching: @escaping () async throws -> URL) {
        Task {
            do {
                let url = try await switching()
                playerController.stop()
                startPlayback(url: url, startPosition: nil, resetTrackSelection: true)
            } catch {
                guard !Task.isCancelled, !error.isCancellation else { return }
                LiveTVErrorReporting.capture(error)
                showPlaybackError(String(localized: "livetv.playback.error"))
            }
        }
    }

    private func handleScenePhaseChange(_ scenePhase: ScenePhase) {
        switch scenePhase {
        case .background:
            playerController.endSpeedBoost()
            systemLevels.suspendBrightness()
            pauseForBackgroundIfNeeded()
            preparePlaybackForBackground()
        case .active:
            systemLevels.resumeBrightness()
            reloadPlaybackAfterBackgroundIfNeeded()
        case .inactive:
            break
        @unknown default:
            break
        }
    }

    /// A picture in picture window keeps playing: it is on screen, so the audio still belongs to it. A SharePlay
    /// session keeps playing too, since pausing here would pause every participant.
    private func pauseForBackgroundIfNeeded() {
        guard !settingsManager.playback.backgroundAudio,
              !viewModel.isLivePlayback,
              !sharePlayCoordinator.isInSession,
              !playerController.isPictureInPictureActive,
              !playerController.isPictureInPictureTransitioning
        else { return }
        // The engine only keeps a pause sent during a reload, so a first load would still autoplay.
        if awaitingMediaLoad {
            shouldPauseAfterMediaLoad = true
            shouldResumeAfterMediaLoad = false
        }
        playerController.pause()
    }

    /// On-demand playback stays loaded in the background so it keeps its Now Playing card: the engine keeps playing
    /// the audio, and releases the video of a paused session itself. Live TV still stops and reloads on return.
    private func preparePlaybackForBackground() {
        guard viewModel.isLivePlayback else { return }
        Task {
            if await viewModel.enterLiveBackground() {
                dismissPlayer()
            }
        }
        guard activePlaybackURL != nil, !needsPlaybackReloadAfterBackground, !playerController.isPictureInPictureActive,
              !playerController.isPictureInPictureTransitioning
        else { return }

        backgroundPlaybackPosition = max(playerController.position, viewModel.position)
        wasPlayingBeforeBackground = !viewModel.isPaused
        captureTrackSelectionForReload()
        needsPlaybackReloadAfterBackground = true
        playerController.stop()
        viewModel.handlePlaybackState(isPaused: true, isBuffering: false)
    }

    private func reloadPlaybackAfterBackgroundIfNeeded() {
        viewModel.leaveLiveBackground()
        playerController.restoreAfterBackground()
        guard needsPlaybackReloadAfterBackground, let url = activePlaybackURL else { return }

        needsPlaybackReloadAfterBackground = false
        activePlaybackURL = nil
        let startPosition = backgroundPlaybackPosition ?? viewModel.position
        backgroundPlaybackPosition = nil
        startPlayback(
            url: url,
            startPosition: startPosition,
            resetTrackSelection: false,
            shouldResumeAfterLoad: wasPlayingBeforeBackground,
            shouldPauseAfterLoad: !wasPlayingBeforeBackground,
        )
        wasPlayingBeforeBackground = false
    }

    private func captureTrackSelectionForReload() {
        pendingRecoveryAudioTrackID = selectedAudioTrackID
        pendingRecoverySubtitleTrackID = selectedSubtitleTrackID
        pendingRecoveryAudioProviderStreamID = audioTracks.first {
            $0.id == selectedAudioTrackID
        }?.providerStreamID
        pendingRecoverySubtitleProviderStreamID = subtitleTracks.first {
            $0.id == selectedSubtitleTrackID
        }?.providerStreamID
        shouldRestoreTracksAfterLoad = true
    }

    private func showControls(temporarily: Bool) {
        pauseScreen.registerInteraction()
        withAnimation(Motion.animation(Motion.controls, reduceMotion: reduceMotion)) {
            controlsVisible = true
        }

        if temporarily || isControlsLocked, !isScrubbing {
            scheduleControlsHide()
        } else {
            hideControlsWorkItem?.cancel()
        }
    }

    private func hideControls() {
        hideControlsWorkItem?.cancel()
        withAnimation(Motion.animation(Motion.controls, reduceMotion: reduceMotion)) {
            controlsVisible = false
        }
    }

    private func scheduleControlsHide() {
        hideControlsWorkItem?.cancel()
        guard activeOffsetBar == nil, !isTracksMenuPresented else { return }

        let workItem = DispatchWorkItem {
            // Paused, the tiles stand in for the pause screen, which the tabletop layout does not show.
            guard !layoutMode.isTabletop || isTabletopLocked || !playerController.isPaused else { return }
            withAnimation(Motion.animation(Motion.controls, reduceMotion: reduceMotion)) {
                controlsVisible = false
            }
        }

        hideControlsWorkItem = workItem
        DispatchQueue.main.asyncAfter(deadline: .now() + controlsHideDelay, execute: workItem)
    }

    private func applyPreferredTracksIfNeeded(audioTracks: [PlayerTrack], subtitleTracks: [PlayerTrack]) {
        if !appliedPreferredAudio,
           let preferredAudioIndex = viewModel.preferredAudioStreamFFIndex,
           let track = audioTracks.first(where: { $0.ffIndex == preferredAudioIndex })
        {
            selectedAudioTrackID = track.id
            appliedPreferredAudio = true
        } else if !appliedPreferredAudio,
                  let track = viewModel.localTrackPickedEarlier(in: audioTracks, type: .audio)
        {
            selectedAudioTrackID = track.id
            playerController.selectAudioTrack(id: track.id)
            appliedPreferredAudio = true
        }

        if !appliedPreferredSubtitle,
           let track = viewModel.preferredSubtitleStreamID.flatMap({ streamID in
               subtitleTracks.first(where: { $0.providerStreamID == streamID })
           }) ?? viewModel.localTrackPickedEarlier(in: subtitleTracks, type: .subtitle)
        {
            selectedSubtitleTrackID = track.id
            playerController.selectSubtitleTrack(
                id: track.id,
                styledASSSubtitles: settingsManager.playback.styledASSSubtitles,
            )
            appliedPreferredSubtitle = true
        }
    }

    private func skipMarker(to marker: SkipSegment) {
        playerController.seek(to: marker.endTime)
        viewModel.position = marker.endTime
        timelinePosition = marker.endTime
        showControls(temporarily: true)
    }

    private func handleAutomaticMarkerSkipIfNeeded() {
        guard !isScrubbing, !sharePlayCoordinator.isInSession, let marker = viewModel.automaticSkipMarker(
            autoSkipIntros: settingsManager.playback.autoSkipIntros,
            autoSkipCredits: settingsManager.playback.autoSkipCredits,
            autoSkipCommercials: settingsManager.playback.autoSkipCommercials,
        ) else {
            return
        }

        playerController.seek(to: marker.endTime)
        viewModel.position = marker.endTime
        timelinePosition = marker.endTime
        showAutomaticSkipFeedback(for: marker)
    }

    private func showAutomaticSkipFeedback(for marker: SkipSegment) {
        showFeedbackMessage(marker.automaticSkipConfirmation, systemImage: "forward.fill")
    }

    private func showFeedbackMessage(
        _ message: String,
        duration: TimeInterval = 2.5,
        systemImage: String? = nil,
    ) {
        feedbackWorkItem?.cancel()

        withAnimation(Motion.animation(Motion.crossfade, reduceMotion: reduceMotion)) {
            feedbackMessage = message
            feedbackSystemImage = systemImage
        }

        let workItem = DispatchWorkItem {
            withAnimation(Motion.animation(Motion.crossfade, reduceMotion: reduceMotion)) {
                feedbackMessage = nil
            }
        }
        feedbackWorkItem = workItem
        DispatchQueue.main.asyncAfter(deadline: .now() + duration, execute: workItem)
    }

    private func skipOverlay(marker: SkipSegment, title: String) -> some View {
        SkipMarkerButton(title: title) {
            skipMarker(to: marker)
        }
        .padding(.trailing, 20)
        .padding(.bottom, 24)
    }

    private func handlePlaybackEnded() {
        let stopsForSleepTimer = sleepTimer.consumePlaybackEnd()
        guard let media = viewModel.media else {
            dismissPlayer(force: true)
            return
        }

        switch media.type {
        case .movie:
            Task {
                await handleMovieCompletion(stopsForSleepTimer: stopsForSleepTimer)
            }
        case .episode:
            Task {
                await handleEpisodeCompletion(for: media, stopsForSleepTimer: stopsForSleepTimer)
            }
        default:
            if !stopsForSleepTimer {
                dismissPlayer(force: true)
            }
        }
    }

    private func handleEpisodeCompletion(for _: MediaItem, stopsForSleepTimer: Bool) async {
        await viewModel.markPlaybackFinished()

        guard viewModel.usesCommonPlaybackQueue, let nextViewModel = viewModel.makeNextPlayerViewModel() else {
            if !stopsForSleepTimer {
                await MainActor.run { dismissPlayer(force: true) }
            }
            return
        }

        if sharePlayCoordinator.isInSession, let next = nextViewModel.media {
            await MainActor.run { sharePlayCoordinator.updateToNextItem(next) }
            return
        }

        // The sleep timer asked to stop here: offer the next episode without counting down to it.
        let autoplay = stopsForSleepTimer ? .disabled : settingsManager.playback.nextEpisodeAutoplay
        if autoplay == .immediately {
            await startPlayback(using: nextViewModel)
        } else {
            nextEpisodePresentation.present(next: nextViewModel, mode: autoplay)
        }
    }

    private func handleMovieCompletion(stopsForSleepTimer: Bool) async {
        await viewModel.markPlaybackFinished()
        guard !stopsForSleepTimer else { return }

        if viewModel.usesCommonPlaybackQueue {
            guard let nextViewModel = viewModel.makeNextPlayerViewModel() else {
                await MainActor.run { dismissPlayer(force: true) }
                return
            }
            if sharePlayCoordinator.isInSession, let next = nextViewModel.media {
                await MainActor.run { sharePlayCoordinator.updateToNextItem(next) }
                return
            }
            await startPlayback(using: nextViewModel)
            return
        }

        await MainActor.run { dismissPlayer(force: true) }
    }

    private func startPlayback(using nextViewModel: PlayerViewModel) async {
        await MainActor.run {
            activePlaybackURL = nil
            viewModel.stopBeforeReplacement()
            viewModel = nextViewModel
        }
        await viewModel.load()
    }

    private func startPlayback(for activity: StrimrWatchActivity) async {
        do {
            let nextViewModel = try await sharePlayCoordinator.playerViewModel(for: activity)
            await startPlayback(using: nextViewModel)
        } catch {
            guard !Task.isCancelled, !error.isCancellation else { return }
            ErrorReporter.capture(error)
            sharePlayCoordinator.errorMessage = String(localized: "sharePlay.error.mediaUnavailable")
        }
    }

    /// The stream is considered lost only once its server is unreachable and the player stalls, so a network drop
    /// plays through what is already buffered and a single failed side request does not interrupt playback.
    private var isStreamingServerUnreachable: Bool {
        isStreamingServerMarkedUnreachable && playerController.isBuffering
    }

    private var isStreamingServerMarkedUnreachable: Bool {
        guard let server = viewModel.streamingServer else { return false }
        return offlineCoordinator.isUnreachable(server)
    }

    /// Streaming cannot continue without its server: stop cleanly and offer the downloaded copy when there is one.
    @discardableResult
    private func handleStreamingServerLost() -> Bool {
        guard !sharePlayCoordinator.isInSession else { return false }
        playerController.pause()
        offlineHandoff = viewModel.prepareOfflineHandoff()
        viewModel.handleStop()
        isShowingOfflineInterruption = true
        return true
    }

    private func syncPlaybackState() {
        viewModel.handlePlaybackState(
            isPaused: playerController.isPaused,
            isBuffering: playerController.isBuffering,
        )
    }

    private var serverRecoveryMessage: String {
        switch serverRecoveryError {
        case .accountUnauthorized:
            String(localized: "player.serverRecovery.accountUnauthorized")
        case .serverUnavailable:
            String(localized: "player.serverRecovery.serverUnavailable")
        case .connectionFailed, .none:
            String(localized: "player.serverRecovery.connectionFailed")
        }
    }

    private func handlePlaybackError(_ message: String) async {
        // The engine can fail on a read from the lost server before the buffer runs out, while it is not stalled yet.
        if isStreamingServerMarkedUnreachable, handleStreamingServerLost() {
            return
        }
        guard !isRecoveringServerAccess else { return }
        isRecoveringServerAccess = true
        defer { isRecoveringServerAccess = false }

        do {
            let recovered = try await viewModel.recoverServerAccessIfUnauthorized()
            guard recovered else {
                showPlaybackError(message)
                return
            }
        } catch let error as MediaServerAccessRecoveryError {
            presentServerRecoveryError(error)
        } catch {
            guard !Task.isCancelled, !error.isCancellation else { return }
            showPlaybackError(message)
        }
    }

    private func reloadPlaybackAfterServerAccessChange(_ generation: Int) async {
        guard !viewModel.isLocalPlayback,
              generation != lastReloadedServerAccessGeneration,
              activePlaybackURL != nil
        else { return }

        lastReloadedServerAccessGeneration = generation
        let position = max(playerController.position, viewModel.position)
        let wasPaused = playerController.isPaused
        pendingRecoveryAudioProviderStreamID = audioTracks.first {
            $0.id == selectedAudioTrackID
        }?.providerStreamID
        pendingRecoverySubtitleProviderStreamID = subtitleTracks.first {
            $0.id == selectedSubtitleTrackID
        }?.providerStreamID
        shouldRestoreTracksAfterLoad = true
        isRecoveringServerAccess = true
        playerController.stop()
        activePlaybackURL = nil

        do {
            let url = try await viewModel.refreshPlaybackSource()
            let isSharePlay = sharePlayCoordinator.isInSession
            startPlayback(
                url: url,
                startPosition: position,
                resetTrackSelection: false,
                shouldResumeAfterLoad: !isSharePlay && !wasPaused,
                shouldPauseAfterLoad: !isSharePlay && wasPaused,
            )
            isRecoveringServerAccess = false
        } catch let error as MediaServerAccessRecoveryError {
            isRecoveringServerAccess = false
            presentServerRecoveryError(error)
        } catch {
            isRecoveringServerAccess = false
            guard !Task.isCancelled, !error.isCancellation else { return }
            presentServerRecoveryError(.connectionFailed)
        }
    }

    private func retryServerAccessRecovery() async {
        guard !isRecoveringServerAccess else { return }
        isShowingServerRecoveryAlert = false
        isRecoveringServerAccess = true
        do {
            try await viewModel.forceServerAccessRecovery()
        } catch let error as MediaServerAccessRecoveryError {
            isRecoveringServerAccess = false
            presentServerRecoveryError(error)
        } catch {
            isRecoveringServerAccess = false
            guard !Task.isCancelled, !error.isCancellation else { return }
            presentServerRecoveryError(.connectionFailed)
        }
    }

    private func exitAfterServerAccessFailure() async {
        let error = serverRecoveryError
        activePlaybackURL = nil
        if sharePlayCoordinator.isInSession {
            sharePlayCoordinator.leave()
        }
        if let error, let server = viewModel.serverIdentity {
            sessionManager.handleTerminalServerAccessFailure(error, server: server)
        }
        dismissPlayer(force: true)
    }

    private func presentServerRecoveryError(_ error: MediaServerAccessRecoveryError) {
        playerController.pause()
        serverRecoveryError = error
        viewModel.clearServerAccessRecoveryError()
        isShowingServerRecoveryAlert = true
    }

    private func showPlaybackError(_ message: String) {
        terminationAlertMessage = message
        showingTerminationAlert = true
        playerController.pause()
    }
}

private struct PlayerSheetRefreshID: Hashable {
    let playbackRate: Float
    let videoZoom: VideoZoom
}

private enum PlayerSheet: String, Identifiable {
    case settings
    case subtitleSearch

    var id: String {
        rawValue
    }
}

private enum PlayerDragIntent: Equatable {
    case adjust(VerticalSwipeAdjustment, startLevel: Double)
    case lockedVolume
    case other
}

private struct PlayerLevelIndicator {
    let adjustment: VerticalSwipeAdjustment
    var level: Double
    var isAdjustable: Bool
}
