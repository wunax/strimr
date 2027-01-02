import SwiftUI

/// What the player controls show.
struct PlayerControlsState {
    var media: MediaItem?
    var isPaused: Bool
    var badges: [PlayerControlBadge]
    var duration: Double?
    var bufferedAhead: Double
    var bufferBasePosition: Double
    var playbackRate: Float
    var showsEndsAtTime: Bool
    var showsClock: Bool
    var isScrubbing: Bool
    var sleepTimer: SleepTimer
    var chapters: [MediaChapter]
    var showsChaptersOnTimeline: Bool
    var skipSegments: [SkipSegment]
    var scrubPreview: PlayerScrubPreview?
    var seekBackwardSeconds: Int
    var seekForwardSeconds: Int
    var isSharePlay: Bool
    var live: PlayerLiveState?
    var showsSubtitleOffsetIndicator: Bool
    var settingsFocusGeneration: Int
    var isShowingPanel: Bool
    var menus: PlayerSystemMenus
    /// What the tabs show below the timeline. Nil without tabs, as in Live TV.
    var tabs: PlayerTabsContent?
    /// The tabs are open, or asked to open with the remote while the controls were hidden.
    var isShowingTabs = false
    /// A fast forward or rewind held from the remote, which the timeline shows and drives.
    var autoScroll: PlayerAutoScroll?

    var seekBackwardSymbol: String {
        Self.seekSymbol(prefix: "gobackward", seconds: seekBackwardSeconds)
    }

    var seekForwardSymbol: String {
        Self.seekSymbol(prefix: "goforward", seconds: seekForwardSeconds)
    }

    /// SF Symbols only number some intervals; the others fall back on the plain arrow.
    private static func seekSymbol(prefix: String, seconds: Int) -> String {
        let supported = [5, 10, 15, 30, 45, 60]
        guard supported.contains(seconds) else { return prefix }
        return "\(prefix).\(seconds)"
    }
}

struct PlayerTabsContent {
    var services: MediaServices?
    var queueItems: [PlaybackQueueItem]
    var queueCurrentIndex: Int
    var showsQueue: Bool
}

struct PlayerSystemMenus {
    /// Resolved only for the open menu, since the player body runs on every position update.
    var sections: (SystemPlayerMenu) -> [PlayerMenuSection]
}

struct PlayerLiveState {
    var behindLiveSeconds: Double
    var isAtLiveEdge: Bool
    var canSwitchPreviousChannel: Bool
    var canSwitchNextChannel: Bool
    var recording: LiveTVPlayerRecordingState?
}

/// What the player controls can do.
struct PlayerControlsActions {
    var playPause: () -> Void
    /// A click on the timeline outside a scrub.
    var timelineClicked: () -> Void
    /// Whether the current move command comes from a swipe rather than from a press on the clickpad.
    var isSwipeMove: () -> Bool
    var seekBackward: () -> Void
    var seekForward: () -> Void
    var scrubbingChanged: (Bool) -> Void
    var scrubbingCancelled: () -> Void
    var userInteraction: () -> Void
    var goLive: () -> Void
    var showLiveChannels: () -> Void
    /// A menu opened or closed, which holds the controls on screen meanwhile.
    var menuPresentationChanged: (Bool) -> Void
    var tabsPresentationChanged: (Bool) -> Void
    var selectChapter: (MediaChapter) -> Void
    var restartFromBeginning: () -> Void
    var selectQueueItem: (Int) -> Void
    var arrowPressed: (_ forward: Bool) -> Void = { _ in }
    var arrowHeld: (_ forward: Bool) -> Void = { _ in }
}

struct PlayerControlBadge: Identifiable {
    var id: String
    var title: String
    var systemImage: String?

    static func playback(resolution: String?, format: PlayerVideoFormatBadge?) -> [PlayerControlBadge] {
        var badges: [PlayerControlBadge] = []
        if let resolution {
            badges.append(PlayerControlBadge(id: "resolution", title: resolution))
        }
        if let format {
            badges.append(PlayerControlBadge(id: format.id, title: format.title, systemImage: "sparkles"))
        }
        return badges
    }
}

/// Room the controls take over the video, so subtitles, messages and statistics stay clear of them.
enum PlayerControlsMetrics {
    static let subtitleInset: CGFloat = 340
    /// With the tabs open.
    static let expandedSubtitleInset: CGFloat = 560
    static let feedbackBottomInset: CGFloat = 340
    static let statisticsTopInset: CGFloat = 110
    static let adjustmentBarBottomInset: CGFloat = 340
}
