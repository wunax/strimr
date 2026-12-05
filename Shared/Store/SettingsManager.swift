import AetherEngine
import Foundation
import Observation

@MainActor
@Observable
final class SettingsManager {
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let storageKey = "strimr.settings"

    private(set) var settings: AppSettings {
        didSet { refreshEffectiveSettings() }
    }

    /// Set by the session when a profile is activated. Without one, changes go to the common values.
    var activeProfileID: String? {
        didSet {
            guard activeProfileID != oldValue else { return }
            refreshEffectiveSettings()
        }
    }

    /// The active profile's copy when it has one, the common values otherwise.
    private(set) var playback: PlaybackSettings
    private(set) var interface: InterfaceSettings

    init(userDefaults: UserDefaults = .standard) {
        defaults = userDefaults
        let stored = defaults.data(forKey: storageKey).flatMap {
            try? JSONDecoder().decode(AppSettings.self, from: $0)
        } ?? AppSettings()
        settings = stored
        playback = stored.playback
        interface = stored.interface
    }

    private func refreshEffectiveSettings() {
        guard let copy = activeProfileID.flatMap({ settings.profileSettings[$0] }) else {
            playback = settings.playback
            interface = settings.interface
            return
        }
        var effectiveInterface = copy.interface
        effectiveInterface.adoptSharedFields(from: settings.interface)
        playback = copy.playback
        interface = effectiveInterface
    }

    var downloads: DownloadSettings {
        settings.downloads
    }

    func setNextEpisodeAutoplay(_ autoplay: NextEpisodeAutoplay) {
        updatePlayback { $0.nextEpisodeAutoplay = autoplay }
    }

    func setSpecialsOrder(_ order: SpecialsOrder) {
        updatePlayback { $0.specialsOrder = order }
    }

    func setDefaultSleepTimer(_ mode: SleepTimerMode?) {
        updatePlayback { $0.defaultSleepTimer = mode }
    }

    func setPlaybackQualityPreset(_ preset: TranscodeQualityPreset) {
        updatePlayback { $0.qualityPreset = preset }
    }

    func setVideoScaleMode(_ mode: PlayerVideoScaleMode) {
        updatePlayback { $0.videoScaleMode = mode }
    }

    func setAutoRotateVideo(_ enabled: Bool) {
        updatePlayback { $0.autoRotateVideo = enabled }
    }

    func setPictureInPicture(_ enabled: Bool) {
        updatePlayback { $0.pictureInPicture = enabled }
    }

    func setBackgroundAudio(_ enabled: Bool) {
        updatePlayback { $0.backgroundAudio = enabled }
    }

    func setAutoSkipIntros(_ enabled: Bool) {
        updatePlayback { $0.autoSkipIntros = enabled }
    }

    func setAutoSkipCredits(_ enabled: Bool) {
        updatePlayback { $0.autoSkipCredits = enabled }
    }

    func setAutoSkipCommercials(_ enabled: Bool) {
        updatePlayback { $0.autoSkipCommercials = enabled }
    }

    func setTranscodeLiveTV(_ enabled: Bool) {
        updatePlayback { $0.transcodeLiveTV = enabled }
    }

    func setTintsLiveTVGuideCategories(_ enabled: Bool) {
        updateInterface { $0.tintsLiveTVGuideCategories = enabled }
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
        updatePlayback { $0.readAhead = readAhead }
    }

    func setCenterClickAction(_ action: PlayerCenterClickAction) {
        updatePlayback { $0.centerClickAction = action }
    }

    func setLosslessAudio(_ enabled: Bool) {
        updatePlayback { $0.losslessAudio = enabled }
    }

    func setSpatialAudioLayout(_ layout: SpatialSpeakerLayout?) {
        updatePlayback { $0.spatialAudioLayout = layout }
    }

    func setNightMode(_ enabled: Bool) {
        updatePlayback { $0.nightMode = enabled }
    }

    func setDialogueBoost(_ boost: DialogueBoost) {
        updatePlayback { $0.dialogueBoost = boost }
    }

    func setRememberTrackSelections(_ enabled: Bool) {
        updatePlayback { $0.rememberTrackSelections = enabled }
    }

    func setShowChaptersOnTimeline(_ enabled: Bool) {
        updatePlayback { $0.showChaptersOnTimeline = enabled }
    }

    func setShowSkipSegmentsOnTimeline(_ enabled: Bool) {
        updatePlayback { $0.showSkipSegmentsOnTimeline = enabled }
    }

    func setShowEndsAtTime(_ enabled: Bool) {
        updatePlayback { $0.showEndsAtTime = enabled }
    }

    func setShowClock(_ enabled: Bool) {
        updatePlayback { $0.showClock = enabled }
    }

    func setShowInfoWhenPaused(_ enabled: Bool) {
        updatePlayback { $0.showInfoWhenPaused = enabled }
    }

    func setShowScrubThumbnailPreviews(_ enabled: Bool) {
        updatePlayback { $0.showScrubThumbnailPreviews = enabled }
    }

    func setGenerateMissingScrubThumbnailPreviews(_ enabled: Bool) {
        updatePlayback { $0.generateMissingScrubThumbnailPreviews = enabled }
    }

    func setStyledASSSubtitles(_ enabled: Bool) {
        updatePlayback { $0.styledASSSubtitles = enabled }
    }

    func setShowSubtitlesOnSkipBack(_ enabled: Bool) {
        updatePlayback { $0.showSubtitlesOnSkipBack = enabled }
    }

    func setAutomaticSubtitleSearch(_ enabled: Bool) {
        updatePlayback { $0.automaticSubtitleSearch = enabled }
    }

    func setSeekBackwardSeconds(_ seconds: Int) {
        updatePlayback { $0.seekBackwardSeconds = seconds }
    }

    func setSeekForwardSeconds(_ seconds: Int) {
        updatePlayback { $0.seekForwardSeconds = seconds }
    }

    func setDefaultPlaybackRate(_ rate: Float) {
        updatePlayback { $0.defaultPlaybackRate = rate }
    }

    func setDoubleTapToSeek(_ enabled: Bool) {
        updatePlayback { $0.doubleTapToSeek = enabled }
    }

    func setSwipeForBrightnessAndVolume(_ enabled: Bool) {
        updatePlayback { $0.swipeForBrightnessAndVolume = enabled }
    }

    func setAudioDelayMilliseconds(_ milliseconds: Int) {
        updatePlayback { $0.audioDelayMilliseconds = PlaybackOffsetRange.audio.clamp(milliseconds) }
    }

    func setSubtitleFontSize(_ fontSize: Int) {
        updatePlayback { $0.subtitleFontSize = fontSize }
    }

    func setSubtitleTextColor(_ color: SubtitleTextColor) {
        updatePlayback { $0.subtitleTextColor = color }
    }

    func setSubtitleBrightness(_ brightness: SubtitleBrightness) {
        updatePlayback { $0.subtitleBrightness = brightness }
    }

    func setSubtitleFontWeight(_ weight: SubtitleFontWeight) {
        updatePlayback { $0.subtitleFontWeight = weight }
    }

    func setSubtitleBackgroundStrength(_ strength: SubtitleBackgroundStrength) {
        updatePlayback { $0.subtitleBackgroundStrength = strength }
    }

    func setSubtitleEdgeStyle(_ style: SubtitleEdgeStyle) {
        updatePlayback { $0.subtitleEdgeStyle = style }
    }

    func setSubtitleVerticalPosition(_ position: SubtitleVerticalPosition) {
        updatePlayback { $0.subtitleVerticalPosition = position }
    }

    func setSubtitleBottomMargin(_ margin: SubtitleBottomMargin) {
        updatePlayback { $0.subtitleBottomMargin = margin }
    }

    func setSubtitleSearchPreferences(_ preferences: SubtitleSearchPreferences) {
        updatePlayback { $0.subtitleSearch = preferences }
    }

    func setExternalPlayer(_ selection: ExternalPlayerSelection?) {
        updatePlayback { $0.externalPlayer = selection }
    }

    func setCustomExternalPlayer(_ player: CustomExternalPlayer) {
        updatePlayback {
            $0.customExternalPlayer = player
            $0.externalPlayer = .custom
        }
    }

    func resetSubtitleAppearance() {
        updatePlayback { $0.resetSubtitleAppearance() }
    }

    func updatePlayback(_ transform: (inout PlaybackSettings) -> Void) {
        if let activeProfileID {
            var copy = profileCopy(activeProfileID)
            transform(&copy.playback)
            settings.profileSettings[activeProfileID] = copy
        } else {
            transform(&settings.playback)
        }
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
        var updated = settings
        updated.interface.homeRowsByProfile[profileID] = nil
        updated.interface.librariesByProfile[profileID] = nil
        updated.profileSettings[profileID] = nil
        settings = updated
        persist()
    }

    // MARK: - Profile copies

    func hasOwnSettings(profileID: String) -> Bool {
        settings.profileSettings[profileID] != nil
    }

    func resetSettings(profileID: String) {
        guard settings.profileSettings.removeValue(forKey: profileID) != nil else { return }
        persist()
    }

    /// Fields shared by every profile (see `InterfaceSettings.adoptSharedFields`) go to the common values, the rest to
    /// the active profile's copy.
    func updateInterface(_ transform: (inout InterfaceSettings) -> Void) {
        var effective = interface
        transform(&effective)
        var updated = settings
        if let activeProfileID {
            updated.interface.adoptSharedFields(from: effective)
            let preferences = effective.withoutSharedFields()
            // A change to shared fields alone must not give the profile its own copy.
            if preferences != interface.withoutSharedFields() {
                var copy = profileCopy(activeProfileID)
                copy.interface = preferences
                updated.profileSettings[activeProfileID] = copy
            }
        } else {
            updated.interface = effective
        }
        settings = updated
        persist()
    }

    private func profileCopy(_ profileID: String) -> ProfileSettings {
        settings.profileSettings[profileID] ?? ProfileSettings(
            playback: settings.playback,
            interface: settings.interface.withoutSharedFields(),
        )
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
        updateInterface { $0.libraryDefaultLayout = layout }
    }

    func setPosterSize(_ size: PosterSize) {
        updateInterface { $0.posterSize = size }
    }

    func setTabBarPlacement(_ placement: TabBarPlacement) {
        updateInterface { $0.tabBarPlacement = placement }
    }

    func setStartupScreen(_ screen: StartupScreen) {
        updateInterface { $0.startupScreen = screen }
    }

    func setThemeMusicVolume(_ volume: ThemeMusicVolume) {
        updateInterface { $0.themeMusicVolume = volume }
    }

    func setShowsTitleLogo(_ enabled: Bool) {
        updateInterface { $0.showsTitleLogo = enabled }
    }

    func setShowsCardLabels(_ enabled: Bool) {
        updateInterface { $0.showsCardLabels = enabled }
    }

    func setShowsWatchStatusBadges(_ enabled: Bool) {
        updateInterface { $0.showsWatchStatusBadges = enabled }
    }

    func setContinueWatchingAction(_ action: ContinueWatchingAction) {
        updateInterface { $0.continueWatchingAction = action }
    }

    func setMergesNextUpIntoContinueWatching(_ enabled: Bool) {
        updateInterface { $0.mergesNextUpIntoContinueWatching = enabled }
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
        updateInterface { $0.homeHero = source }
    }

    func setHomeHeroIncludesTrending(_ enabled: Bool) {
        updateInterface { $0.homeHeroIncludesTrending = enabled }
    }

    func setHeroSize(_ size: HeroSize) {
        updateInterface { $0.heroSize = size }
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
        updateInterface { $0.displayCollections = enabled }
    }

    func setDisplayPlaylists(_ enabled: Bool) {
        updateInterface { $0.displayPlaylists = enabled }
    }

    func setDisplayFavoritesTab(_ enabled: Bool) {
        updateInterface { $0.displayFavoritesTab = enabled }
    }

    func setDisplayDownloadsTab(_ enabled: Bool) {
        updateInterface { $0.displayDownloadsTab = enabled }
    }

    func setDisplayLiveTVTab(_ enabled: Bool) {
        updateInterface { $0.displayLiveTVTab = enabled }
    }

    func setDisplayExploreTab(_ enabled: Bool) {
        updateInterface { $0.displayExploreTab = enabled }
    }

    func setMultiServerSearchEnabled(_ enabled: Bool) {
        updateInterface { $0.multiServerSearchEnabled = enabled }
    }

    func setGroupsSearchResults(_ enabled: Bool) {
        updateInterface { $0.groupsSearchResults = enabled }
    }

    func setSpoilerProtection(_ level: SpoilerProtectionLevel) {
        updateInterface { $0.spoilerProtection = level }
    }

    func setLandscapeEpisodeArtwork(_ artwork: LandscapeEpisodeArtwork) {
        updateInterface { $0.landscapeEpisodeArtwork = artwork }
    }

    func setPortraitEpisodeArtwork(_ artwork: PortraitEpisodeArtwork) {
        updateInterface { $0.portraitEpisodeArtwork = artwork }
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
