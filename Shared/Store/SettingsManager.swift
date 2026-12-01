import AetherEngine
import Foundation
import Observation

@MainActor
@Observable
final class SettingsManager {
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let storageKey = "strimr.settings"

    private(set) var settings: AppSettings

    init(userDefaults: UserDefaults = .standard) {
        defaults = userDefaults
        if let data = defaults.data(forKey: storageKey),
           let stored = try? JSONDecoder().decode(AppSettings.self, from: data)
        {
            settings = stored
        } else {
            settings = AppSettings()
        }
    }

    var playback: PlaybackSettings {
        settings.playback
    }

    var interface: InterfaceSettings {
        settings.interface
    }

    var downloads: DownloadSettings {
        settings.downloads
    }

    func setNextEpisodeAutoplay(_ autoplay: NextEpisodeAutoplay) {
        settings.playback.nextEpisodeAutoplay = autoplay
        persist()
    }

    func setSpecialsOrder(_ order: SpecialsOrder) {
        settings.playback.specialsOrder = order
        persist()
    }

    func setDefaultSleepTimer(_ mode: SleepTimerMode?) {
        settings.playback.defaultSleepTimer = mode
        persist()
    }

    func setPlaybackQualityPreset(_ preset: TranscodeQualityPreset) {
        settings.playback.qualityPreset = preset
        persist()
    }

    func setVideoScaleMode(_ mode: PlayerVideoScaleMode) {
        settings.playback.videoScaleMode = mode
        persist()
    }

    func setAutoRotateVideo(_ enabled: Bool) {
        settings.playback.autoRotateVideo = enabled
        persist()
    }

    func setPictureInPicture(_ enabled: Bool) {
        settings.playback.pictureInPicture = enabled
        persist()
    }

    func setBackgroundAudio(_ enabled: Bool) {
        settings.playback.backgroundAudio = enabled
        persist()
    }

    func setAutoSkipIntros(_ enabled: Bool) {
        settings.playback.autoSkipIntros = enabled
        persist()
    }

    func setAutoSkipCredits(_ enabled: Bool) {
        settings.playback.autoSkipCredits = enabled
        persist()
    }

    func setAutoSkipCommercials(_ enabled: Bool) {
        settings.playback.autoSkipCommercials = enabled
        persist()
    }

    func setTranscodeLiveTV(_ enabled: Bool) {
        settings.playback.transcodeLiveTV = enabled
        persist()
    }

    func setTintsLiveTVGuideCategories(_ enabled: Bool) {
        settings.interface.tintsLiveTVGuideCategories = enabled
        persist()
    }

    func setLiveTVSection(_ section: String, server: ServerIdentity) {
        let key = liveTVKey(server)
        guard settings.interface.liveTVSectionByServer[key] != section else { return }
        settings.interface.liveTVSectionByServer[key] = section
        persist()
    }

    func liveTVSection(server: ServerIdentity) -> String? {
        settings.interface.liveTVSectionByServer[liveTVKey(server)]
    }

    func setLiveTVChannelSort(_ sort: LiveTVChannelSort, server: ServerIdentity) {
        let key = liveTVKey(server)
        guard settings.interface.liveTVChannelSortByServer[key] != sort else { return }
        settings.interface.liveTVChannelSortByServer[key] = sort
        persist()
    }

    func liveTVChannelSort(server: ServerIdentity) -> LiveTVChannelSort {
        settings.interface.liveTVChannelSortByServer[liveTVKey(server)] ?? .number
    }

    private func liveTVKey(_ server: ServerIdentity) -> String {
        "\(server.provider.rawValue):\(server.id)"
    }

    func setReadAhead(_ readAhead: PlaybackReadAhead) {
        settings.playback.readAhead = readAhead
        persist()
    }

    func setPlayerControlsStyle(_ style: PlayerControlsStyle) {
        settings.playback.playerControlsStyle = style
        persist()
    }

    func setCenterClickAction(_ action: PlayerCenterClickAction) {
        settings.playback.centerClickAction = action
        persist()
    }

    func setLosslessAudio(_ enabled: Bool) {
        settings.playback.losslessAudio = enabled
        persist()
    }

    func setSpatialAudioLayout(_ layout: SpatialSpeakerLayout?) {
        settings.playback.spatialAudioLayout = layout
        persist()
    }

    func setNightMode(_ enabled: Bool) {
        settings.playback.nightMode = enabled
        persist()
    }

    func setDialogueBoost(_ boost: DialogueBoost) {
        settings.playback.dialogueBoost = boost
        persist()
    }

    func setRememberTrackSelections(_ enabled: Bool) {
        settings.playback.rememberTrackSelections = enabled
        persist()
    }

    func setShowChaptersOnTimeline(_ enabled: Bool) {
        settings.playback.showChaptersOnTimeline = enabled
        persist()
    }

    func setShowSkipSegmentsOnTimeline(_ enabled: Bool) {
        settings.playback.showSkipSegmentsOnTimeline = enabled
        persist()
    }

    func setShowEndsAtTime(_ enabled: Bool) {
        settings.playback.showEndsAtTime = enabled
        persist()
    }

    func setShowClock(_ enabled: Bool) {
        settings.playback.showClock = enabled
        persist()
    }

    func setShowInfoWhenPaused(_ enabled: Bool) {
        settings.playback.showInfoWhenPaused = enabled
        persist()
    }

    func setShowScrubThumbnailPreviews(_ enabled: Bool) {
        settings.playback.showScrubThumbnailPreviews = enabled
        persist()
    }

    func setGenerateMissingScrubThumbnailPreviews(_ enabled: Bool) {
        settings.playback.generateMissingScrubThumbnailPreviews = enabled
        persist()
    }

    func setStyledASSSubtitles(_ enabled: Bool) {
        settings.playback.styledASSSubtitles = enabled
        persist()
    }

    func setShowSubtitlesOnSkipBack(_ enabled: Bool) {
        settings.playback.showSubtitlesOnSkipBack = enabled
        persist()
    }

    func setAutomaticSubtitleSearch(_ enabled: Bool) {
        settings.playback.automaticSubtitleSearch = enabled
        persist()
    }

    func setSeekBackwardSeconds(_ seconds: Int) {
        settings.playback.seekBackwardSeconds = seconds
        persist()
    }

    func setSeekForwardSeconds(_ seconds: Int) {
        settings.playback.seekForwardSeconds = seconds
        persist()
    }

    func setDefaultPlaybackRate(_ rate: Float) {
        settings.playback.defaultPlaybackRate = rate
        persist()
    }

    func setDoubleTapToSeek(_ enabled: Bool) {
        settings.playback.doubleTapToSeek = enabled
        persist()
    }

    func setSwipeForBrightnessAndVolume(_ enabled: Bool) {
        settings.playback.swipeForBrightnessAndVolume = enabled
        persist()
    }

    func setAudioDelayMilliseconds(_ milliseconds: Int) {
        settings.playback.audioDelayMilliseconds = PlaybackOffsetRange.audio.clamp(milliseconds)
        persist()
    }

    func setSubtitleFontSize(_ fontSize: Int) {
        settings.playback.subtitleFontSize = fontSize
        persist()
    }

    func setSubtitleTextColor(_ color: SubtitleTextColor) {
        settings.playback.subtitleTextColor = color
        persist()
    }

    func setSubtitleBrightness(_ brightness: SubtitleBrightness) {
        settings.playback.subtitleBrightness = brightness
        persist()
    }

    func setSubtitleFontWeight(_ weight: SubtitleFontWeight) {
        settings.playback.subtitleFontWeight = weight
        persist()
    }

    func setSubtitleBackgroundStrength(_ strength: SubtitleBackgroundStrength) {
        settings.playback.subtitleBackgroundStrength = strength
        persist()
    }

    func setSubtitleEdgeStyle(_ style: SubtitleEdgeStyle) {
        settings.playback.subtitleEdgeStyle = style
        persist()
    }

    func setSubtitleVerticalPosition(_ position: SubtitleVerticalPosition) {
        settings.playback.subtitleVerticalPosition = position
        persist()
    }

    func setSubtitleBottomMargin(_ margin: SubtitleBottomMargin) {
        settings.playback.subtitleBottomMargin = margin
        persist()
    }

    func setSubtitleSearchPreferences(_ preferences: SubtitleSearchPreferences) {
        settings.playback.subtitleSearch = preferences
        persist()
    }

    func setExternalPlayer(_ selection: ExternalPlayerSelection?) {
        settings.playback.externalPlayer = selection
        persist()
    }

    func setCustomExternalPlayer(_ player: CustomExternalPlayer) {
        settings.playback.customExternalPlayer = player
        settings.playback.externalPlayer = .custom
        persist()
    }

    func resetSubtitleAppearance() {
        settings.playback.resetSubtitleAppearance()
        persist()
    }

    func updatePlayback(_ transform: (inout PlaybackSettings) -> Void) {
        transform(&settings.playback)
        persist()
    }

    func setHiddenLibraryIds(_ ids: [String]) {
        settings.interface.hiddenLibraryIds = ids.sorted()
        persist()
    }

    func setLibraryDisplayed(_ libraryId: String, displayed: Bool) {
        var hiddenIds = Set(settings.interface.hiddenLibraryIds)
        if displayed {
            hiddenIds.remove(libraryId)
        } else {
            hiddenIds.insert(libraryId)
        }
        settings.interface.hiddenLibraryIds = hiddenIds.sorted()
        persist()
    }

    func setNavigationLibraryIds(_ ids: [String]) {
        settings.interface.navigationLibraryIds = ids
        persist()
    }

    func homeRowPreferences(for scopeID: String) -> HomeRowPreferences {
        settings.interface.homeRowsByScope[scopeID] ?? HomeRowPreferences()
    }

    func setHomeRowVisibility(_ rowID: String, visible: Bool, scopeID: String) {
        var preferences = homeRowPreferences(for: scopeID)
        preferences.setRow(rowID, visible: visible)
        settings.interface.homeRowsByScope[scopeID] = preferences
        persist()
    }

    func setHomeRowOrder(_ rowIDs: [String], scopeID: String) {
        var preferences = homeRowPreferences(for: scopeID)
        preferences.setOrder(rowIDs)
        settings.interface.homeRowsByScope[scopeID] = preferences
        persist()
    }

    func resetHomeRows(scopeID: String) {
        settings.interface.homeRowsByScope.removeValue(forKey: scopeID)
        persist()
    }

    // MARK: - Home rows (per profile)

    func homeRowPreferences(profileID: String) -> HomeRowPreferences {
        settings.interface.homeRowsByProfile[profileID] ?? HomeRowPreferences()
    }

    func setHomeRowVisibility(_ rowID: String, visible: Bool, profileID: String) {
        var preferences = homeRowPreferences(profileID: profileID)
        preferences.setRow(rowID, visible: visible)
        settings.interface.homeRowsByProfile[profileID] = preferences
        persist()
    }

    func setHomeRowOrder(_ rowIDs: [String], profileID: String) {
        var preferences = homeRowPreferences(profileID: profileID)
        preferences.setOrder(rowIDs)
        settings.interface.homeRowsByProfile[profileID] = preferences
        persist()
    }

    func setHomeRowStyle(_ style: HomeRowStyle, of row: HomeRow, profileID: String) {
        var preferences = homeRowPreferences(profileID: profileID)
        preferences.setStyle(style, of: row)
        settings.interface.homeRowsByProfile[profileID] = preferences
        persist()
    }

    func resetHomeRows(profileID: String) {
        settings.interface.homeRowsByProfile.removeValue(forKey: profileID)
        persist()
    }

    // MARK: - Libraries (per profile)

    func libraryPreferences(profileID: String) -> LibraryPreferences {
        settings.interface.librariesByProfile[profileID] ?? LibraryPreferences()
    }

    func updateLibraryPreferences(profileID: String, _ transform: (inout LibraryPreferences) -> Void) {
        var preferences = libraryPreferences(profileID: profileID)
        transform(&preferences)
        guard preferences != libraryPreferences(profileID: profileID) else { return }
        settings.interface.librariesByProfile[profileID] = preferences.isEmpty ? nil : preferences
        persist()
    }

    /// Forgets the libraries a server stopped returning, for every profile. Only call it after a successful load.
    func pruneLibraries(of server: ServerIdentity, keeping libraryIDs: Set<String>) {
        var changed = false
        for (profileID, preferences) in settings.interface.librariesByProfile {
            var pruned = preferences
            pruned.pruneLibraries(of: server, keeping: libraryIDs)
            if pruned != preferences {
                settings.interface.librariesByProfile[profileID] = pruned.isEmpty ? nil : pruned
                changed = true
            }
        }
        if changed {
            persist()
        }
    }

    // MARK: - Cleanup

    /// Removes the rows and libraries of servers whose account was removed, for every profile. Servers that are only
    /// unreachable or disabled must keep their settings.
    func removeSettings(of servers: Set<ServerIdentity>) {
        guard !servers.isEmpty else { return }
        for (profileID, preferences) in settings.interface.homeRowsByProfile {
            var cleaned = preferences
            cleaned.removeRows(of: servers)
            settings.interface.homeRowsByProfile[profileID] = cleaned.isEmpty ? nil : cleaned
        }
        for (profileID, preferences) in settings.interface.librariesByProfile {
            var cleaned = preferences
            cleaned.removeLibraries(of: servers)
            settings.interface.librariesByProfile[profileID] = cleaned.isEmpty ? nil : cleaned
        }
        persist()
    }

    func removeSettings(profileID: String) {
        settings.interface.homeRowsByProfile[profileID] = nil
        settings.interface.librariesByProfile[profileID] = nil
        persist()
    }

    func updateInterface(_ transform: (inout InterfaceSettings) -> Void) {
        transform(&settings.interface)
        persist()
    }

    func libraryBrowsePreferences(for key: String) -> LibraryBrowsePreferences {
        settings.interface.libraryBrowseByKey[key] ?? LibraryBrowsePreferences()
    }

    func setLibraryBrowsePreferences(_ preferences: LibraryBrowsePreferences, for key: String) {
        guard settings.interface.libraryBrowseByKey[key] != preferences else { return }
        settings.interface.libraryBrowseByKey[key] = preferences
        persist()
    }

    func movieCardStyle(for library: Library) -> MovieLibraryCardStyle {
        settings.interface.movieLibraryCardStyles[library.identity.stableKey] ?? .portrait
    }

    func movieCardStyle(for media: MediaDisplayItem) -> MovieLibraryCardStyle? {
        guard let item = media.playableItem, let libraryID = item.librarySectionID else { return nil }
        let key = LibraryIdentity(server: item.identity.server, libraryID: libraryID).stableKey
        return settings.interface.movieLibraryCardStyles[key] ?? .portrait
    }

    func setMovieCardStyle(_ style: MovieLibraryCardStyle, for library: Library) {
        let key = library.identity.stableKey
        settings.interface.movieLibraryCardStyles[key] = style == .portrait ? nil : style
        persist()
    }

    func movieContentName(for library: Library) -> MovieLibraryContentName {
        settings.interface.movieLibraryContentNames[library.identity.stableKey] ?? .movies
    }

    func movieContentName(for media: MediaDisplayItem) -> MovieLibraryContentName? {
        guard let item = media.playableItem, item.type == .movie,
              let libraryID = item.librarySectionID
        else { return nil }
        let key = LibraryIdentity(server: item.identity.server, libraryID: libraryID).stableKey
        return settings.interface.movieLibraryContentNames[key] ?? .movies
    }

    func setMovieContentName(_ name: MovieLibraryContentName, for library: Library) {
        let key = library.identity.stableKey
        settings.interface.movieLibraryContentNames[key] = name == .movies ? nil : name
        persist()
    }

    func collectionCountLabel(_ count: Int?, in library: Library) -> String? {
        let name: MovieLibraryContentName = library.type == .movie ? movieContentName(for: library) : .items
        return count.map { name.countLabel($0) }
    }

    var customLibraryLayoutCount: Int {
        settings.interface.libraryBrowseByKey.values.count { $0.layout != nil }
    }

    func resetLibraryLayouts() {
        for (key, preferences) in settings.interface.libraryBrowseByKey where preferences.layout != nil {
            var preferences = preferences
            preferences.layout = nil
            settings.interface.libraryBrowseByKey[key] = preferences == LibraryBrowsePreferences() ? nil : preferences
        }
        persist()
    }

    func setLibraryDefaultLayout(_ layout: LibraryDefaultLayout) {
        settings.interface.libraryDefaultLayout = layout
        persist()
    }

    func setPosterSize(_ size: PosterSize) {
        settings.interface.posterSize = size
        persist()
    }

    func setTabBarPlacement(_ placement: TabBarPlacement) {
        settings.interface.tabBarPlacement = placement
        persist()
    }

    func setStartupScreen(_ screen: StartupScreen) {
        settings.interface.startupScreen = screen
        persist()
    }

    func setThemeMusicVolume(_ volume: ThemeMusicVolume) {
        settings.interface.themeMusicVolume = volume
        persist()
    }

    func setShowsTitleLogo(_ enabled: Bool) {
        settings.interface.showsTitleLogo = enabled
        persist()
    }

    func setShowsCardLabels(_ enabled: Bool) {
        settings.interface.showsCardLabels = enabled
        persist()
    }

    func setShowsWatchStatusBadges(_ enabled: Bool) {
        settings.interface.showsWatchStatusBadges = enabled
        persist()
    }

    func setContinueWatchingAction(_ action: ContinueWatchingAction) {
        settings.interface.continueWatchingAction = action
        persist()
    }

    func setMergesNextUpIntoContinueWatching(_ enabled: Bool) {
        settings.interface.mergesNextUpIntoContinueWatching = enabled
        persist()
    }

    func setCombinesRecentlyAddedEpisodes(_ enabled: Bool) {
        settings.interface.combinesRecentlyAddedEpisodes = enabled
        persist()
    }

    func setHidesWatchedRecentlyAddedEpisodes(_ enabled: Bool) {
        settings.interface.hidesWatchedRecentlyAddedEpisodes = enabled
        persist()
    }

    func setHomeHero(_ source: HomeHeroSource) {
        settings.interface.homeHero = source
        persist()
    }

    func setHomeHeroIncludesTrending(_ enabled: Bool) {
        settings.interface.homeHeroIncludesTrending = enabled
        persist()
    }

    /// Kept apart from the settings: it changes every day and holds whole items.
    func featuredSelection(profileID: String) -> FeaturedSelection? {
        defaults.data(forKey: featuredSelectionKey(profileID)).flatMap {
            try? JSONDecoder().decode(FeaturedSelection.self, from: $0)
        }
    }

    func setFeaturedSelection(_ selection: FeaturedSelection, profileID: String) {
        guard let data = try? JSONEncoder().encode(selection) else { return }
        defaults.set(data, forKey: featuredSelectionKey(profileID))
    }

    private func featuredSelectionKey(_ profileID: String) -> String {
        "strimr.home.featured.\(profileID)"
    }

    func setDisplayCollections(_ enabled: Bool) {
        settings.interface.displayCollections = enabled
        persist()
    }

    func setDisplayPlaylists(_ enabled: Bool) {
        settings.interface.displayPlaylists = enabled
        persist()
    }

    func setDisplayFavoritesTab(_ enabled: Bool) {
        settings.interface.displayFavoritesTab = enabled
        persist()
    }

    func setDisplayDownloadsTab(_ enabled: Bool) {
        settings.interface.displayDownloadsTab = enabled
        persist()
    }

    func setDisplayLiveTVTab(_ enabled: Bool) {
        settings.interface.displayLiveTVTab = enabled
        persist()
    }

    func setDisplayExploreTab(_ enabled: Bool) {
        settings.interface.displayExploreTab = enabled
        persist()
    }

    func setMultiServerSearchEnabled(_ enabled: Bool) {
        settings.interface.multiServerSearchEnabled = enabled
        persist()
    }

    func setGroupsSearchResults(_ enabled: Bool) {
        settings.interface.groupsSearchResults = enabled
        persist()
    }

    func setSpoilerProtection(_ level: SpoilerProtectionLevel) {
        settings.interface.spoilerProtection = level
        persist()
    }

    func setLandscapeEpisodeArtwork(_ artwork: LandscapeEpisodeArtwork) {
        settings.interface.landscapeEpisodeArtwork = artwork
        persist()
    }

    func setPortraitEpisodeArtwork(_ artwork: PortraitEpisodeArtwork) {
        settings.interface.portraitEpisodeArtwork = artwork
        persist()
    }

    func setDownloadWiFiOnly(_ enabled: Bool) {
        settings.downloads.wifiOnly = enabled
        persist()
    }

    func setDownloadQualityPreset(_ preset: TranscodeQualityPreset) {
        settings.downloads.qualityPreset = preset
        persist()
    }

    func setOfflineCacheLimit(megabytes: Int) {
        settings.downloads.offlineCacheLimitMB = megabytes
        persist()
    }

    private func persist() {
        do {
            let data = try JSONEncoder().encode(settings)
            defaults.set(data, forKey: storageKey)
        } catch {
            ErrorReporter.capture(error)
        }
    }
}
