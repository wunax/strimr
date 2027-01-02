import SwiftUI

struct PlayerView: View {
    @Environment(\.scenePhase) private var scenePhase
    @Environment(SessionManager.self) private var sessionManager
    @Environment(SettingsManager.self) private var settingsManager
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(SharePlayCoordinator.self) private var sharePlayCoordinator
    @Environment(\.accessibilityVoiceOverEnabled) private var isVoiceOverEnabled
    @State var viewModel: PlayerViewModel
    let onExit: () -> Void
    @State private var playerController = PlayerController()
    @State private var controlsVisible = true
    @State private var hideControlsWorkItem: DispatchWorkItem?
    @State private var feedbackWorkItem: DispatchWorkItem?
    @State private var feedbackMessage: String?
    @State private var feedbackSystemImage: String?
    @State private var isScrubbing = false
    @State private var videoFormatBadge: PlayerVideoFormatBadge?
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
    @State private var sheetPresentation = IsolatedSheetPresentation<PlayerSettingsSheet>()
    @State private var isSearchingSubtitles = false
    @State private var videoAreaSize = CGSize.zero
    @State private var settingsFocusGeneration = 0
    @State private var seekFeedback: SeekFeedback?
    @State private var seekFeedbackWorkItem: DispatchWorkItem?
    @State private var showingTerminationAlert = false
    @State private var terminationAlertMessage = ""
    @State private var subtitleSearchErrorMessage = ""
    @State private var showingSubtitleSearchError = false
    @State private var activePlaybackURL: URL?
    @State private var needsPlaybackReloadAfterBackground = false
    @State private var backgroundPlaybackPosition: Double?
    @State private var wasPlayingBeforeBackground = false
    @State private var shouldResumeAfterMediaLoad = false
    @State private var shouldPauseAfterMediaLoad = false
    @State private var isRecoveringServerAccess = false
    @State private var isShowingServerRecoveryAlert = false
    @State private var isShowingLiveChannels = false
    @State private var liveRecordingRequest: LiveTVRecordingAction?
    @State private var liveRecordingOptionsProgram: LiveTVProgram?
    @State private var serverRecoveryError: MediaServerAccessRecoveryError?
    @State private var lastReloadedServerAccessGeneration = -1
    @State private var nextEpisodePresentation = NextEpisodePresentation()
    @State private var sleepTimer = SleepTimer()
    @State private var pauseScreen = PauseScreenPresentation()
    @State private var qualityNoticeMessage: String?
    @State private var activeAdjustmentBar: PlayerAdjustmentBar?
    @State private var showsPlaybackStatistics = false
    @State private var isSystemMenuPresented = false
    @State private var isShowingSystemTabs = false
    @State private var autoScroll: PlayerAutoScroll?
    @State private var resumesFromAutoScroll = false
    /// Where playback stood when the last left or right press started, before its move command seeked.
    @State private var arrowPressOrigin: Double?
    /// Where the playhead stood when that press started: the previewed position while a swipe scrub runs.
    @State private var arrowPressStart: Double?
    @State private var touchMonitor = PlayerTouchMonitor()
    @FocusState private var focusedPlayerSurface: PlayerFocusTarget?

    // Measured on the system player of tvOS 27.
    private static let controlsHideDelay: TimeInterval = 3
    private static let controlsHideDelayAfterResume: TimeInterval = 5
    private static let controlsHideDelayAfterUp: TimeInterval = 8
    private let seekFeedbackDelay: TimeInterval = 1.2

    private var seekBackwardInterval: Double {
        Double(settingsManager.playback.seekBackwardSeconds)
    }

    private var timelineSkipSegments: [SkipSegment] {
        settingsManager.playback.showSkipSegmentsOnTimeline ? viewModel.markers : []
    }

    private var seekForwardInterval: Double {
        Double(settingsManager.playback.seekForwardSeconds)
    }

    init(
        viewModel: PlayerViewModel,
        onExit: @escaping () -> Void,
    ) {
        _viewModel = State(initialValue: viewModel)
        self.onExit = onExit
    }

    var body: some View {
        configuredPlayerView
    }

    private var configuredPlayerView: some View {
        let base = AnyView(
            playerScene
                .overlay {
                    playerOverlay
                        .disabled(sheetPresentation.item != nil || activeAdjustmentBar != nil)
                        .accessibilityHidden(sheetPresentation.item != nil)
                        .opacity(sheetPresentation.item != nil ? 0 : 1)
                },
        )

        let lifecycle = AnyView(
            base
                .background {
                    PlayerTouchSurface(
                        monitor: touchMonitor,
                        onBegan: handleTouchBegan,
                        onReveal: revealControlsOnTouch,
                        onEnded: scheduleHideAfterTouch,
                    )
                }
                .onAppear {
                    guard activePlaybackURL == nil else { return }
                    playerController.onMediaLoaded = handleMediaLoaded
                    playerController.onLiveDemuxFailure = fallBackToServerTranscode
                    playerController.onPlaybackEnded = handlePlaybackEnded
                    playerController.onPartChangeRequested = openPart(at:)
                    configureSleepTimer()
                    showControls(temporarily: true)
                    playbackRate = viewModel.initialPlaybackRate(
                        settings: settingsManager.playback,
                        isSharePlay: sharePlayCoordinator.isInSession,
                    )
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
                    // A full-screen cover over the player makes it disappear without ending playback.
                    guard !isSearchingSubtitles, liveRecordingOptionsProgram == nil else { return }
                    nextEpisodePresentation.cancel()
                    sleepTimer.cancel()
                    pauseScreen.cancel()
                    viewModel.handleStop()
                    hideControlsWorkItem?.cancel()
                    feedbackWorkItem?.cancel()
                    seekFeedbackWorkItem?.cancel()
                    playerController.stop()
                    if sharePlayCoordinator.isInSession {
                        sharePlayCoordinator.leave()
                    }
                    sharePlayCoordinator.detachPlayer(playerController)
                }
                .onPlayPauseCommand {
                    togglePlayPause()
                }
                .onExitCommand {
                    handleExitCommand()
                }
                .task {
                    guard activePlaybackURL == nil else { return }
                    viewModel.liveRoutePreference = settingsManager.playback
                        .transcodeLiveTV ? .serverTranscode : .automatic
                    await viewModel.load(quality: settingsManager.playback.qualityPreset)
                }
                .task(id: automaticSubtitleSearchKey) {
                    await searchMissingSubtitle()
                }
                .task(id: autoScroll != nil) {
                    await runAutoScroll()
                }
                .toast($automaticSubtitleToast),
        )

        let playbackStateObservers = AnyView(
            lifecycle
                .onChange(of: viewModel.playbackURL) { _, newURL in
                    startPlaybackIfNeeded(url: newURL)
                }
                .onChange(of: playerController.isPaused) { _, isPaused in
                    syncPlaybackState()
                    sleepTimer.handlePlaybackStateChange(isPaused: isPaused)
                    handlePauseChangeForControls(isPaused: isPaused)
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
                },
        )

        let playbackObservers = AnyView(
            playbackStateObservers
                .onChange(of: playerController.errorMessage) { _, newValue in
                    guard let newValue else { return }
                    Task { await handlePlaybackError(newValue) }
                }
                .onChange(of: controlsVisible) { _, isVisible in
                    if nextEpisodePresentation.isPresented || sleepTimer.isPromptPresented {
                        focusedPlayerSurface = nil
                        return
                    }

                    if isVisible {
                        focusedPlayerSurface = nil
                        return
                    }
                    isShowingSystemTabs = false
                    finishAutoScroll(commit: false)

                    focusHiddenControlsTarget(hasSkipOverlay: viewModel.activeSkipMarker != nil)
                }
                .onChange(of: viewModel.activeSkipMarker != nil) { _, hasSkipOverlay in
                    guard !controlsVisible else { return }
                    focusHiddenControlsTarget(hasSkipOverlay: hasSkipOverlay)
                }
                .onChange(of: nextEpisodePresentation.isPresented) { _, isPresented in
                    guard isPresented else { return }

                    hideTabs()
                    hideControlsWorkItem?.cancel()
                    focusedPlayerSurface = nil
                    withAnimation(Motion.animation(Motion.controls, reduceMotion: reduceMotion)) {
                        controlsVisible = false
                    }
                }
                .onChange(of: sleepTimer.isPromptPresented) { _, isPresented in
                    if isPresented {
                        if activeAdjustmentBar != nil {
                            closeAdjustmentBar()
                        }
                        sheetPresentation.item = nil
                        hideTabs()
                        hideControlsWorkItem?.cancel()
                        focusedPlayerSurface = nil
                        withAnimation(Motion.animation(Motion.controls, reduceMotion: reduceMotion)) {
                            controlsVisible = false
                        }
                    } else {
                        showControls(temporarily: true)
                    }
                }
                .onChange(of: isPauseScreenEligible, initial: true) { _, isEligible in
                    pauseScreen.update(isEligible: isEligible)
                }
                .onChange(of: pauseScreen.isPresented) { _, isPresented in
                    guard isPresented else { return }
                    hideControlsWorkItem?.cancel()
                    withAnimation(Motion.animation(Motion.controls, reduceMotion: reduceMotion)) {
                        controlsVisible = false
                    }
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
                .onChange(of: scenePhase) { _, newValue in
                    handleScenePhaseChange(newValue)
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
                    }
                },
        )

        return sessionObservers
            .overlay {
                ZStack {
                    if let sheet = sheetPresentation.item {
                        TVContextPanelView {
                            playbackSettingsSheet(sheet)
                        }
                        .transition(.move(edge: .trailing))
                        .onExitCommand { closeSettingsPanel() }
                        .onPlayPauseCommand { togglePlayPause() }
                    }
                }
                .animation(Motion.animation(Motion.panel, reduceMotion: reduceMotion), value: sheetPresentation.item)
            }
            .overlay {
                switch activeAdjustmentBar {
                case let .offset(kind):
                    offsetBar(kind)
                case .zoom:
                    zoomBar
                case nil:
                    EmptyView()
                }
            }
            .taskPresentation(isPresented: $isSearchingSubtitles, onDismiss: {
                refreshTracks()
                // The search opens straight from the subtitles menu: the focus goes back to its button.
                settingsFocusGeneration += 1
            }) {
                playbackSettingsSheet(.subtitleSearch)
            }
            .liveTVRecordingFlow(
                viewModel: viewModel,
                request: $liveRecordingRequest,
                optionsProgram: $liveRecordingOptionsProgram,
            ) { message, systemImage in
                showFeedbackMessage(message, systemImage: systemImage)
            }
            .alert("player.termination.title", isPresented: $showingTerminationAlert) {
                Button("player.termination.dismiss") {
                    dismissPlayer()
                }
            } message: {
                Text(terminationAlertMessage)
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
    }

    private var playerScene: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            PlayerSurfaceView(controller: playerController, zoomScale: videoZoomScale)
                .ignoresSafeArea()
                .contentShape(Rectangle())
                .onGeometryChange(for: CGSize.self) { $0.size } action: { videoAreaSize = $0 }

            SubtitleOverlayView(
                cues: playerController.subtitleCues,
                currentTime: playerController.subtitlePosition,
                maxCueDuration: playerController.subtitleMaxCueDuration,
                appearance: settingsManager.playback.subtitleAppearance,
                controlsInset: subtitleControlsInset,
                videoSize: playerController.sourceVideoSize,
                assRenderer: playerController.assRenderer,
                activeSubtitleCodec: playerController.activeSubtitleCodec,
                videoZoomScale: videoZoomScale,
                samplePreviewText: isShowingSubtitleAppearance ? subtitleAppearanceAvailability.samplePreviewText : nil,
                textTrailingInset: isShowingSubtitleAppearance ? PlayerSubtitleAppearanceView.coveredWidth : 0,
            )
            .ignoresSafeArea()
            .opacity(pauseScreen.isPresented ? 0 : 1)

            LiveTVPlayerBackdrop(viewModel: viewModel, hidesBanner: isShowingLiveChannels || controlsVisible)
        }
        .onChange(of: viewModel.media?.metadataRatingKey, initial: true) { _, context in
            playerController.prepareVideoZoom(for: context, persistedMode: settingsManager.playback.videoScaleMode)
        }
    }

    private var videoFillScale: Double {
        VideoZoom.fillScale(
            video: playerController.displayVideoSize ?? playerController.sourceVideoSize,
            container: videoAreaSize,
        )
    }

    private var videoZoomScale: Double {
        playerController.videoZoom.scale(fillScale: videoFillScale)
    }

    private func selectVideoZoom(_ zoom: VideoZoom) {
        withAnimation(Motion.animation(Motion.focus, reduceMotion: reduceMotion)) {
            playerController.setVideoZoom(zoom)
        }
        if let mode = zoom.persistedMode {
            settingsManager.setVideoScaleMode(mode)
        }
    }

    private var isShowingSubtitleAppearance: Bool {
        sheetPresentation.item == .subtitleAppearance
    }

    private var subtitleAppearanceAvailability: SubtitleAppearanceAvailability {
        playerController.subtitleAppearanceAvailability(burnsSubtitles: viewModel.burnsSubtitles)
    }

    private var subtitleControlsInset: CGFloat {
        // The controls are hidden behind the settings panel, and would misrepresent the subtitle position.
        guard controlsVisible, !isShowingSubtitleAppearance else { return 0 }
        return isShowingSystemTabs
            ? PlayerControlsMetrics.expandedSubtitleInset
            : PlayerControlsMetrics.subtitleInset
    }

    private var controlsState: PlayerControlsState {
        PlayerControlsState(
            media: viewModel.media,
            isPaused: viewModel.isPaused,
            badges: PlayerControlBadge.playback(
                resolution: viewModel.media?.playbackResolutionLabel,
                format: videoFormatBadge,
            ),
            duration: viewModel.duration,
            bufferedAhead: viewModel.bufferedAhead,
            bufferBasePosition: viewModel.position,
            playbackRate: playbackRate,
            showsEndsAtTime: settingsManager.playback.showEndsAtTime,
            showsClock: settingsManager.playback.showClock,
            isScrubbing: isScrubbing,
            sleepTimer: sleepTimer,
            chapters: viewModel.chapters,
            showsChaptersOnTimeline: settingsManager.playback.showChaptersOnTimeline,
            skipSegments: timelineSkipSegments,
            scrubPreview: playerController.scrubPreview,
            seekBackwardSeconds: settingsManager.playback.seekBackwardSeconds,
            seekForwardSeconds: settingsManager.playback.seekForwardSeconds,
            isSharePlay: sharePlayCoordinator.isInSession,
            live: viewModel.isLivePlayback
                ? PlayerLiveState(
                    behindLiveSeconds: playerController.behindLiveSeconds,
                    isAtLiveEdge: playerController.isAtLiveEdge,
                    canSwitchPreviousChannel: viewModel.canSwitchToPreviousLiveChannel,
                    canSwitchNextChannel: viewModel.canSwitchToNextLiveChannel,
                    recording: viewModel.liveRecordingState,
                )
                : nil,
            showsSubtitleOffsetIndicator: playerController.subtitleDelayMilliseconds != 0,
            settingsFocusGeneration: settingsFocusGeneration,
            isShowingPanel: sheetPresentation.item != nil || activeAdjustmentBar != nil,
            menus: systemMenus,
            tabs: canShowTabs
                ? PlayerTabsContent(
                    services: viewModel.artworkServices,
                    queueItems: viewModel.queueItems,
                    queueCurrentIndex: viewModel.queueCurrentIndex ?? 0,
                    showsQueue: showsQueueTab,
                )
                : nil,
            isShowingTabs: isShowingSystemTabs,
            autoScroll: autoScroll,
        )
    }

    private var systemMenus: PlayerSystemMenus {
        PlayerSystemMenus { menu in
            switch menu {
            case .subtitles: systemSubtitlesMenu
            case .audio: systemAudioMenu
            case .record: systemRecordMenu
            case .more: systemMoreMenu
            }
        }
    }

    private var systemSubtitlesMenu: [PlayerMenuSection] {
        PlayerMenus.subtitles(PlayerMenus.Subtitles(
            tracks: settingsSubtitleTracks,
            selectedTrackID: selectedSubtitleTrackID,
            canSearch: viewModel.canSearchSubtitles,
            canResetTrackSelections: viewModel.canResetRememberedTrackSelections,
            sync: playerController.offsetMenuItem(.subtitles, burnsSubtitles: viewModel.burnsSubtitles),
            appearance: subtitleAppearanceAvailability,
            onSelect: selectSubtitleTrack(_:),
            onSearch: { isSearchingSubtitles = true },
            onResetTrackSelections: { viewModel.resetRememberedTrackSelections() },
            onSync: openOffsetBar(_:),
            onAppearance: { sheetPresentation.item = .subtitleAppearance },
        ))
    }

    private var systemAudioMenu: [PlayerMenuSection] {
        let playback = settingsManager.playback
        return PlayerMenus.audio(PlayerMenus.Audio(
            tracks: settingsAudioTracks,
            selectedTrackID: selectedAudioTrackID,
            nightMode: playback.nightMode,
            dialogueBoost: playback.dialogueBoost,
            isAudioShapingAvailable: playerController.isAudioShapingAvailable,
            sync: playerController.offsetMenuItem(.audio, burnsSubtitles: viewModel.burnsSubtitles),
            onSelect: selectAudioTrack(_:),
            onToggleNightMode: { setNightMode(!settingsManager.playback.nightMode) },
            onSelectDialogueBoost: selectDialogueBoost(_:),
            onSync: openOffsetBar(_:),
        ))
    }

    private var systemRecordMenu: [PlayerMenuSection] {
        let recording = viewModel.liveRecordingState
        return PlayerMenus.record(
            actions: recording?.actions ?? [],
            isSubmitting: recording?.isSubmitting ?? false,
            onAction: { liveRecordingRequest = $0 },
        )
    }

    private var systemMoreMenu: [PlayerMenuSection] {
        PlayerMenus.more(PlayerMenus.More(
            isLive: viewModel.isLivePlayback,
            playbackRate: playbackRate,
            quality: viewModel.selectedQuality,
            versions: viewModel.showsVersionSelection ? viewModel.versionOptions : [],
            zoom: playerController.videoZoom,
            fillScale: videoFillScale,
            sleepTimerMode: sleepTimer.mode,
            sleepTimerDeadline: sleepTimer.deadline,
            sleepTimerModes: SleepTimerMode.available(
                isLive: viewModel.isLivePlayback,
                hasChapters: viewModel.hasNavigableChapters,
            ),
            mediaKind: viewModel.media?.type,
            isSharePlay: sharePlayCoordinator.isInSession,
            showsStatistics: showsPlaybackStatistics,
            canSwitchPreviousChannel: viewModel.canSwitchToPreviousLiveChannel,
            canSwitchNextChannel: viewModel.canSwitchToNextLiveChannel,
            onSelectRate: selectPlaybackRate(_:),
            onSelectQuality: { selectQuality($0) },
            onSelectVersion: selectVersion(_:),
            onSelectZoom: selectVideoZoom(_:),
            onCustomZoom: openZoomBar,
            onSelectSleepTimer: selectSleepTimer(_:),
            onExtendSleepTimer: { sleepTimer.extend() },
            onToggleStatistics: { showsPlaybackStatistics.toggle() },
            onPreviousChannel: { switchLiveChannel(by: -1) },
            onNextChannel: { switchLiveChannel(by: 1) },
        ))
    }

    private var controlsActions: PlayerControlsActions {
        PlayerControlsActions(
            playPause: togglePlayPause,
            timelineClicked: handleTimelineClick,
            isSwipeMove: { touchMonitor.isSwipeMove },
            seekBackward: { jump(by: -seekBackwardInterval) },
            seekForward: { jump(by: seekForwardInterval) },
            scrubbingChanged: handleScrubbing(editing:),
            scrubbingCancelled: cancelScrubbing,
            userInteraction: { showControls(temporarily: true) },
            goLive: playerController.seekToLiveEdge,
            showLiveChannels: {
                controlsVisible = false
                isShowingLiveChannels = true
            },
            menuPresentationChanged: handleSystemMenuPresentation(_:),
            tabsPresentationChanged: handleSystemTabsPresentation(_:),
            selectChapter: selectChapter(_:),
            restartFromBeginning: restartFromBeginning,
            selectQueueItem: selectQueueItem(at:),
            arrowPressed: handleArrowPress(forward:),
            arrowHeld: handleArrowHold(forward:),
        )
    }

    private var controlsLayer: some View {
        SystemPlayerControlsView(state: controlsState, actions: controlsActions, position: timelineBinding)
    }

    private var playerOverlay: some View {
        let activeMarker = viewModel.activeSkipMarker
        let skipTitle = activeMarker?.skipTitle
        let hasSkipOverlay = activeMarker != nil

        return ZStack {
            if !controlsVisible, !isShowingLiveChannels, !hasSkipOverlay,
               !sleepTimer.isPromptPresented
            {
                Color.clear
                    .contentShape(Rectangle())
                    .focusable()
                    .focused($focusedPlayerSurface, equals: .controlsProxy)
                    .onTapGesture(perform: handleHiddenControlsClick)
                    .onMoveCommand { direction in
                        handleMoveCommand(direction)
                    }
                    .playerArrowHold(
                        isEnabled: focusedPlayerSurface == .controlsProxy,
                        onPress: handleArrowPress(forward:),
                        onHold: handleArrowHold(forward:),
                    )
            }

            if viewModel.isBuffering || isRecoveringServerAccess {
                bufferingOverlay
            }

            if showsPlaybackStatistics {
                PlaybackStatisticsOverlay(controller: playerController, viewModel: viewModel)
                    .padding(.top, controlsVisible ? PlayerControlsMetrics.statisticsTopInset : 0)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    .animation(Motion.animation(Motion.controls, reduceMotion: reduceMotion), value: controlsVisible)
                    .transition(.opacity)
            }

            if controlsVisible {
                controlsLayer
                    .transition(.opacity)
            }

            if !controlsVisible, let activeMarker, let skipTitle {
                skipOverlay(marker: activeMarker, title: skipTitle)
                    .onMoveCommand { direction in
                        handleSkipOverlayMoveCommand(direction)
                    }
                    .playerArrowHold(
                        isEnabled: focusedPlayerSurface == .skipOverlay,
                        onPress: handleArrowPress(forward:),
                        onHold: handleArrowHold(forward:),
                    )
            }

            if let seekFeedback {
                seekFeedbackOverlay(seekFeedback)
            }

            if let feedbackMessage {
                PlayerFeedbackView(message: feedbackMessage, systemImage: feedbackSystemImage)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                    .padding(.bottom, controlsVisible ? PlayerControlsMetrics.feedbackBottomInset : 48)
                    .transition(.opacity.combined(with: .scale(scale: 0.96)))
                    .allowsHitTesting(false)
            }

            if pauseScreen.isPresented, let media = viewModel.media {
                PauseScreenOverlay(
                    media: media,
                    position: viewModel.position,
                    duration: viewModel.duration,
                    playbackRate: playbackRate,
                    showsEndsAtTime: settingsManager.playback.showEndsAtTime,
                    isLive: viewModel.isLivePlayback,
                )
                .transition(.opacity)
            }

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

            LiveTVChannelPanelOverlay(
                viewModel: viewModel,
                isPresented: $isShowingLiveChannels,
                onSelectChannel: switchLiveChannel(to:),
            )
        }
        .animation(Motion.animation(Motion.controls, reduceMotion: reduceMotion), value: pauseScreen.isPresented)
    }

    private var canShowTabs: Bool {
        viewModel.media != nil && !viewModel.isLivePlayback
    }

    private var showsQueueTab: Bool {
        viewModel.hasNavigableQueue && viewModel.artworkServices != nil
    }

    private var bufferingOverlay: some View {
        VStack {
            Spacer()

            HStack(spacing: 8) {
                ProgressView()
                    .progressViewStyle(.circular)
                    .tint(.white)

                Text("player.status.buffering")
                    .font(.facts.weight(.semibold))
                    .foregroundStyle(.textPrimary)
                    .videoTextShadow()
            }
        }
        .padding(.bottom, 20)
    }

    @ViewBuilder
    private func playbackSettingsSheet(_ sheet: PlayerSettingsSheet) -> some View {
        switch sheet {
        case .subtitleAppearance:
            PlayerSubtitleAppearanceView(availability: subtitleAppearanceAvailability)
        case .subtitleSearch:
            if let services = viewModel.subtitleSearchServices {
                SubtitleSearchView(
                    itemID: viewModel.currentRatingKey,
                    titlePlaceholder: viewModel.subtitleSearchTitlePlaceholder,
                    services: services,
                    onAttached: handleAttachedSubtitle(_:),
                )
            }
        }
    }

    private func offsetBar(_ kind: PlaybackOffsetKind) -> some View {
        let alignment = PlayerOffsetBar.alignment(for: settingsManager.playback.subtitleVerticalPosition)
        let edge: Edge.Set = alignment == .top ? .top : .bottom
        let inset: CGFloat = alignment == .top || !controlsVisible
            ? 40
            : PlayerControlsMetrics.adjustmentBarBottomInset
        return PlayerOffsetBar(
            controller: playerController,
            kind: kind,
            burnsSubtitles: viewModel.burnsSubtitles,
            onDone: closeAdjustmentBar,
        )
        .focusSection()
        .padding(edge, inset)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: alignment)
        .transition(.opacity)
        .onExitCommand { closeAdjustmentBar() }
        .onPlayPauseCommand { togglePlayPause() }
    }

    private var zoomBar: some View {
        let alignment = PlayerOffsetBar.alignment(for: settingsManager.playback.subtitleVerticalPosition)
        return PlayerZoomBar(
            controller: playerController,
            fillScale: videoFillScale,
            resetZoom: VideoZoom(settingsManager.playback.videoScaleMode),
            onDone: closeAdjustmentBar,
        )
        .focusSection()
        .padding(alignment == .top ? .top : .bottom, 40)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: alignment)
        .transition(.opacity)
        .onExitCommand { closeAdjustmentBar() }
        .onPlayPauseCommand { togglePlayPause() }
    }

    private var timelineBinding: Binding<Double> {
        Binding(
            get: { timelinePosition },
            set: { timelinePosition = $0 },
        )
    }

    private func togglePlayPause() {
        if autoScroll != nil {
            finishAutoScroll(commit: true)
            return
        }
        if sleepTimer.isPromptPresented {
            sleepTimer.pauseNow()
            return
        }
        playerController.togglePlayback()
        // The zoom bar keeps the picture clear, and its open bar would keep the controls from hiding again.
        if activeAdjustmentBar == .zoom {
            pauseScreen.registerInteraction()
            return
        }
        showControls(temporarily: true)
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
        closeSettingsPanel()
        showFeedbackMessage(
            String(localized: "player.sleepTimer.confirmation \(mode.title(for: viewModel.media?.type))"),
        )
    }

    private func selectQuality(_ quality: TranscodeQualityPreset, force: Bool = false) {
        guard force || quality != viewModel.selectedQuality else { return }
        let position = max(playerController.position, viewModel.position)
        let wasPaused = playerController.isPaused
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
        closeSettingsPanel()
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

    private func openOffsetBar(_ kind: PlaybackOffsetKind) {
        sheetPresentation.item = nil
        hideControlsWorkItem?.cancel()
        withAnimation(Motion.animation(Motion.panel, reduceMotion: reduceMotion)) {
            activeAdjustmentBar = .offset(kind)
            controlsVisible = true
        }
    }

    /// Hides the controls so the whole picture shows while the zoom changes.
    private func openZoomBar() {
        sheetPresentation.item = nil
        hideControlsWorkItem?.cancel()
        withAnimation(Motion.animation(Motion.panel, reduceMotion: reduceMotion)) {
            activeAdjustmentBar = .zoom
            controlsVisible = false
        }
    }

    private func closeAdjustmentBar() {
        if case .offset = activeAdjustmentBar {
            playerController.commitAudioDelay()
        } else if let mode = playerController.videoZoom.persistedMode {
            settingsManager.setVideoScaleMode(mode)
        }
        withAnimation(Motion.animation(Motion.panel, reduceMotion: reduceMotion)) {
            activeAdjustmentBar = nil
        }
        settingsFocusGeneration += 1
        showControls(temporarily: true)
    }

    private func closeSettingsPanel() {
        sheetPresentation.item = nil
        settingsFocusGeneration += 1
        showControls(temporarily: true)
    }

    private func handleExitCommand() {
        if autoScroll != nil {
            finishAutoScroll(commit: false)
            return
        }
        if dismissPauseScreen() {
            return
        }
        if sleepTimer.isPromptPresented {
            sleepTimer.continueAfterPrompt()
            return
        }
        if activeAdjustmentBar != nil {
            closeAdjustmentBar()
            return
        }
        if sheetPresentation.item != nil {
            closeSettingsPanel()
            return
        }
        if nextEpisodePresentation.isPresented {
            nextEpisodePresentation.cancel()
            dismissPlayer(force: true)
            return
        }

        if controlsVisible, !isScrubbing {
            hideControlsWorkItem?.cancel()
            withAnimation(Motion.animation(Motion.controls, reduceMotion: reduceMotion)) {
                controlsVisible = false
            }
            return
        }

        if sharePlayCoordinator.isInSession {
            sharePlayCoordinator.leave()
        }
        dismissPlayer(force: true)
    }

    private func restartFromBeginning() {
        playerController.seek(to: 0)
        viewModel.position = 0
        timelinePosition = 0
        if playerController.isPaused {
            playerController.resume()
        }
        hideTabs()
    }

    private func selectChapter(_ chapter: MediaChapter) {
        playerController.seek(to: chapter.startTime)
        viewModel.position = chapter.startTime
        timelinePosition = chapter.startTime
        hideTabs()
    }

    private func showTabs() {
        guard canShowTabs else { return }
        isShowingSystemTabs = true
        showControls(temporarily: false)
    }

    private func hideTabs() {
        guard isShowingSystemTabs else { return }
        isShowingSystemTabs = false
        showControls(temporarily: true)
    }

    private func selectQueueItem(at index: Int) {
        guard let currentIndex = viewModel.queueCurrentIndex,
              index != currentIndex
        else {
            hideTabs()
            return
        }

        guard let nextViewModel = viewModel.makePlayerViewModel(
            at: index,
            shouldResumeFromOffset: true,
        ) else { return }

        hideTabs()
        Task {
            await startPlayback(using: nextViewModel)
        }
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

    private func quickSeek(by seconds: Double) {
        let origin = playerController.seekOrigin
        playerController.seek(by: seconds)
        showSeekFeedback(.next(
            after: seekFeedback,
            forward: seconds > 0,
            origin: origin,
            target: playerController.seekOrigin,
        ))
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

    private func dismissPlayer(force _: Bool = false) {
        hideControlsWorkItem?.cancel()
        onExit()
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

    private var canAutoScroll: Bool {
        !viewModel.isLivePlayback
            && (viewModel.duration ?? 0) > 0
            && sheetPresentation.item == nil
            && activeAdjustmentBar == nil
            && !isShowingSystemTabs
            && !isSystemMenuPresented
            && !isShowingLiveChannels
            && !nextEpisodePresentation.isPresented
            && !sleepTimer.isPromptPresented
    }

    private func handleArrowPress(forward: Bool) {
        if autoScroll != nil {
            autoScroll?.press(forward: forward)
        } else {
            arrowPressOrigin = playerController.seekOrigin
            arrowPressStart = isScrubbing ? timelinePosition : playerController.seekOrigin
        }
    }

    /// The press that started the hold already jumped or stepped; the fast forward starts from before it.
    private func handleArrowHold(forward: Bool) {
        guard autoScroll == nil, canAutoScroll else { return }
        let origin = arrowPressOrigin ?? playerController.seekOrigin
        let start = arrowPressStart ?? origin
        seekFeedbackWorkItem?.cancel()
        seekFeedback = nil
        playerController.pause()
        if !isScrubbing {
            isScrubbing = true
            playerController.beginScrubPreviewing(at: start)
        }
        timelinePosition = start
        autoScroll = PlayerAutoScroll(origin: origin, forward: forward)
        showControls(temporarily: false)
    }

    private func runAutoScroll() async {
        let clock = ContinuousClock()
        var last = clock.now
        while !Task.isCancelled, let autoScroll {
            try? await Task.sleep(for: .milliseconds(33))
            guard !Task.isCancelled, let duration = viewModel.duration else { return }
            let now = clock.now
            // Time spent with the app suspended must not move the playhead on resume.
            let elapsed = min((now - last) / .seconds(1), 0.1)
            timelinePosition = autoScroll.advance(
                timelinePosition,
                by: elapsed,
                upperBound: duration,
            )
            last = now
        }
    }

    /// Plays from the reached position, or from where the fast forward started when cancelled.
    private func finishAutoScroll(commit: Bool) {
        guard let autoScroll else { return }
        endAutoScrollSession()
        let target = commit ? timelinePosition : autoScroll.origin
        playerController.seek(to: target)
        viewModel.position = target
        timelinePosition = target
        resumesFromAutoScroll = true
        playerController.resume()
    }

    private func endAutoScrollSession() {
        autoScroll = nil
        arrowPressOrigin = nil
        arrowPressStart = nil
        isScrubbing = false
        playerController.endScrubPreviewing()
    }

    private func cancelScrubbing() {
        isScrubbing = false
        playerController.endScrubPreviewing()
        timelinePosition = viewModel.position
        scheduleControlsHide()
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
            preparePlaybackForBackground()
        case .active:
            reloadPlaybackAfterBackgroundIfNeeded()
        case .inactive:
            break
        @unknown default:
            break
        }
    }

    private func preparePlaybackForBackground() {
        if viewModel.isLivePlayback {
            Task {
                if await viewModel.enterLiveBackground() {
                    dismissPlayer()
                }
            }
        }
        guard activePlaybackURL != nil, !needsPlaybackReloadAfterBackground else { return }

        backgroundPlaybackPosition = max(playerController.position, viewModel.position)
        wasPlayingBeforeBackground = !viewModel.isPaused
        captureTrackSelectionForReload()
        needsPlaybackReloadAfterBackground = true
        playerController.stop()
        viewModel.handlePlaybackState(isPaused: true, isBuffering: false)
    }

    private func reloadPlaybackAfterBackgroundIfNeeded() {
        viewModel.leaveLiveBackground()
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
        guard !nextEpisodePresentation.isPresented, !sleepTimer.isPromptPresented else { return }

        focusedPlayerSurface = nil

        withAnimation(Motion.animation(Motion.controls, reduceMotion: reduceMotion)) {
            controlsVisible = true
        }

        if temporarily, !isScrubbing {
            scheduleControlsHide()
        } else {
            hideControlsWorkItem?.cancel()
        }
    }

    private var isPauseScreenEligible: Bool {
        settingsManager.playback.showInfoWhenPaused
            && playerController.isPaused
            && !playerController.isBuffering
            && viewModel.media != nil
            && !isScrubbing
            && !isVoiceOverEnabled
            && !isSearchingSubtitles
            && sheetPresentation.item == nil
            && !isShowingSystemTabs
            && !isSystemMenuPresented
            && activeAdjustmentBar == nil
            && viewModel.activeSkipMarker == nil
            && !nextEpisodePresentation.isPresented
            && !sleepTimer.isPromptPresented
            && !isRecoveringServerAccess
            && !showingTerminationAlert
            && !showingSubtitleSearchError
            && !isShowingServerRecoveryAlert
            && qualityNoticeMessage == nil
            && viewModel.launchNotice == nil
    }

    private func handlePauseChangeForControls(isPaused: Bool) {
        if isPaused {
            guard !pauseScreen.isPresented, !isShowingLiveChannels,
                  activeAdjustmentBar != .zoom
            else { return }
            showControls(temporarily: false)
        } else if controlsVisible {
            scheduleControlsHide(
                after: resumesFromAutoScroll ? Self.controlsHideDelay : Self.controlsHideDelayAfterResume,
            )
        }
        resumesFromAutoScroll = false
    }

    private func handleTouchBegan() {
        guard controlsVisible else { return }
        hideControlsWorkItem?.cancel()
    }

    /// A tap or a resting finger brings the controls up, as in the system player.
    private func revealControlsOnTouch() {
        // Live TV lands on its channel button, and a contextual action would lose the focus: the click that often
        // follows the touch would then do something else. VoiceOver reads the screen by touch.
        guard !controlsVisible, !isVoiceOverEnabled, !viewModel.isLivePlayback,
              viewModel.activeSkipMarker == nil, activeAdjustmentBar == nil, sheetPresentation.item == nil,
              !nextEpisodePresentation.isPresented, !sleepTimer.isPromptPresented,
              !showingTerminationAlert, !showingSubtitleSearchError, !isShowingServerRecoveryAlert,
              qualityNoticeMessage == nil
        else { return }
        touchMonitor.hasRevealedControls = true
        showControls(temporarily: true)
    }

    private func scheduleHideAfterTouch() {
        guard controlsVisible else { return }
        scheduleControlsHide()
    }

    /// With the click set to show the controls, a finger that rested first has already done so.
    private func handleTimelineClick() {
        if touchMonitor.hasRevealedControls, settingsManager.playback.centerClickAction == .showControls {
            touchMonitor.hasRevealedControls = false
            showControls(temporarily: true)
            return
        }
        togglePlayPause()
    }

    private func handleHiddenControlsClick() {
        let result = PlayerCenterClickResult.resolve(
            setting: settingsManager.playback.centerClickAction,
            hasContextualAction: viewModel.activeSkipMarker != nil,
            isPauseScreenPresented: pauseScreen.isPresented,
        )
        switch result {
        case .activateContextualAction:
            if let marker = viewModel.activeSkipMarker {
                skipMarker(to: marker)
            }
        case .resumeFromPauseScreen:
            _ = dismissPauseScreen()
            playerController.resume()
        case .togglePlayPause:
            togglePlayPause()
        case .showControls:
            showControls(temporarily: true)
        }
    }

    /// Returns whether the pause screen was visible, in which case the input only dismisses it.
    private func dismissPauseScreen() -> Bool {
        guard pauseScreen.registerInteraction() else { return false }
        showControls(temporarily: true)
        return true
    }

    private func handleSystemTabsPresentation(_ isPresented: Bool) {
        guard isShowingSystemTabs != isPresented else { return }
        isShowingSystemTabs = isPresented
        if isPresented {
            hideControlsWorkItem?.cancel()
        } else {
            scheduleControlsHide()
        }
    }

    private func handleSystemMenuPresentation(_ isPresented: Bool) {
        isSystemMenuPresented = isPresented
        if isPresented {
            hideControlsWorkItem?.cancel()
        } else {
            scheduleControlsHide()
        }
    }

    private func scheduleControlsHide(after delay: TimeInterval = controlsHideDelay) {
        hideControlsWorkItem?.cancel()
        // The controls stay up for the whole pause, until the pause screen takes their place.
        guard sheetPresentation.item == nil, activeAdjustmentBar == nil, !playerController.isPaused,
              !isScrubbing, !isSystemMenuPresented, !isShowingSystemTabs, !touchMonitor.isTouching
        else { return }

        let workItem = DispatchWorkItem {
            withAnimation(Motion.animation(Motion.controls, reduceMotion: reduceMotion)) {
                controlsVisible = false
            }
        }

        hideControlsWorkItem = workItem
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: workItem)
    }

    private func applyPreferredTracksIfNeeded(audioTracks: [PlayerTrack], subtitleTracks: [PlayerTrack]) {
        if !appliedPreferredAudio,
           let preferredAudioIndex = viewModel.preferredAudioStreamFFIndex,
           let track = audioTracks.first(where: { $0.ffIndex == preferredAudioIndex })
        {
            selectedAudioTrackID = track.id
            appliedPreferredAudio = true
        }

        if !appliedPreferredSubtitle,
           let preferredSubtitleStreamID = viewModel.preferredSubtitleStreamID,
           let track = subtitleTracks.first(where: { $0.providerStreamID == preferredSubtitleStreamID })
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
        SystemPlayerContextualAction(title: title) {
            skipMarker(to: marker)
        }
        .focused($focusedPlayerSurface, equals: .skipOverlay)
    }

    private func focusHiddenControlsTarget(hasSkipOverlay: Bool) {
        let target: PlayerFocusTarget = hasSkipOverlay ? .skipOverlay : .controlsProxy
        DispatchQueue.main.async {
            guard !controlsVisible,
                  !nextEpisodePresentation.isPresented,
                  !sleepTimer.isPromptPresented
            else { return }
            focusedPlayerSurface = target
        }
    }

    private func seekFeedbackOverlay(_ feedback: SeekFeedback) -> some View {
        VStack {
            Spacer()
            SeekFeedbackView(feedback: feedback)
            Spacer()
        }
        .padding(.bottom, 120)
    }

    private func handleMoveCommand(_ direction: MoveCommandDirection) {
        guard !nextEpisodePresentation.isPresented, !dismissPauseScreen() else { return }

        if direction == .left || direction == .right, touchMonitor.isSwipeMove {
            // The system player only skips for a press. The skip button keeps the focus.
            if !controlsVisible, viewModel.activeSkipMarker == nil {
                showControls(temporarily: true)
            }
            return
        }

        switch direction {
        case .up:
            showControls(temporarily: true)
            scheduleControlsHide(after: Self.controlsHideDelayAfterUp)
        case .left:
            guard !controlsVisible else { return }
            quickSeek(by: -seekBackwardInterval)
        case .right:
            guard !controlsVisible else { return }
            quickSeek(by: seekForwardInterval)
        case .down:
            guard !controlsVisible else { return }
            showTabs()
        default:
            break
        }
    }

    private func handleSkipOverlayMoveCommand(_ direction: MoveCommandDirection) {
        handleMoveCommand(direction)

        guard !controlsVisible, viewModel.activeSkipMarker != nil else { return }

        DispatchQueue.main.async {
            guard !controlsVisible, viewModel.activeSkipMarker != nil else { return }
            focusedPlayerSurface = .skipOverlay
        }
    }

    private func showSeekFeedback(_ feedback: SeekFeedback) {
        seekFeedbackWorkItem?.cancel()
        seekFeedback = feedback

        let workItem = DispatchWorkItem {
            withAnimation(Motion.animation(Motion.crossfade, reduceMotion: reduceMotion)) {
                seekFeedback = nil
            }
        }

        seekFeedbackWorkItem = workItem
        DispatchQueue.main.asyncAfter(deadline: .now() + seekFeedbackDelay, execute: workItem)
    }

    private func handlePlaybackEnded() {
        let stopsForSleepTimer = sleepTimer.consumePlaybackEnd()
        guard let media = viewModel.media else {
            dismissPlayer()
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
                dismissPlayer()
            }
        }
    }

    private func handleEpisodeCompletion(for _: MediaItem, stopsForSleepTimer: Bool) async {
        await viewModel.markPlaybackFinished()

        guard viewModel.usesCommonPlaybackQueue, let nextViewModel = viewModel.makeNextPlayerViewModel() else {
            if !stopsForSleepTimer {
                await MainActor.run { dismissPlayer() }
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
                await MainActor.run { dismissPlayer() }
                return
            }
            if sharePlayCoordinator.isInSession, let next = nextViewModel.media {
                await MainActor.run { sharePlayCoordinator.updateToNextItem(next) }
                return
            }
            await startPlayback(using: nextViewModel)
            return
        }

        await MainActor.run { dismissPlayer() }
    }

    private func startPlayback(using nextViewModel: PlayerViewModel) async {
        await MainActor.run {
            // The outgoing item's fast forward must neither seek nor resume the new one.
            if autoScroll != nil {
                endAutoScrollSession()
            }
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

private enum PlayerAdjustmentBar: Hashable {
    case offset(PlaybackOffsetKind)
    case zoom
}

private enum PlayerSettingsSheet: String, Identifiable {
    case subtitleAppearance
    case subtitleSearch

    var id: String {
        rawValue
    }
}

private enum PlayerFocusTarget: Hashable {
    case controlsProxy
    case skipOverlay
}
