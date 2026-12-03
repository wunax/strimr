import Foundation
@testable import Strimr
import Testing

@MainActor
struct SettingsManagerProfileTests {
    private let defaults = TestDefaults.make()
    private let server = ServerIdentity(provider: .plex, id: "server")

    @Test func `a profile without its own copy reads the common values`() {
        let settings = SettingsManager(userDefaults: defaults)
        settings.setSubtitleFontSize(80)
        settings.setPosterSize(.large)

        settings.activeProfileID = "a"

        #expect(settings.playback.subtitleFontSize == 80)
        #expect(settings.interface.posterSize == .large)
        #expect(!settings.hasOwnSettings(profileID: "a"))
    }

    @Test func `the first change creates the profile copy from the common values`() {
        let settings = SettingsManager(userDefaults: defaults)
        settings.setAudioDelayMilliseconds(-200)
        settings.activeProfileID = "a"

        settings.setSubtitleFontSize(120)
        settings.setShowsCardLabels(false)

        #expect(settings.hasOwnSettings(profileID: "a"))
        #expect(settings.playback.subtitleFontSize == 120)
        #expect(settings.playback.audioDelayMilliseconds == -200)
        #expect(settings.interface.showsCardLabels == false)
        #expect(settings.settings.playback.subtitleFontSize == PlaybackSettings().subtitleFontSize)
        #expect(settings.settings.interface.showsCardLabels)
    }

    @Test func `changes without an active profile go to the common values`() {
        let settings = SettingsManager(userDefaults: defaults)

        settings.setDefaultPlaybackRate(1.5)

        #expect(settings.settings.playback.defaultPlaybackRate == 1.5)
        #expect(settings.settings.profileSettings.isEmpty)
    }

    @Test func `settings of one profile do not leak into another`() {
        let settings = SettingsManager(userDefaults: defaults)
        settings.activeProfileID = "a"
        settings.setNightMode(true)
        settings.setSpoilerProtection(.full)

        settings.activeProfileID = "b"

        #expect(settings.playback.nightMode == false)
        #expect(settings.interface.spoilerProtection == .off)

        settings.activeProfileID = "a"

        #expect(settings.playback.nightMode)
        #expect(settings.interface.spoilerProtection == .full)
    }

    @Test func `shared interface fields stay common with a profile copy`() {
        let settings = SettingsManager(userDefaults: defaults)
        settings.activeProfileID = "a"
        settings.setPosterSize(.small)

        settings.setLiveTVChannelSort(.name, server: server)
        settings.setLibraryBrowsePreferences(LibraryBrowsePreferences(layout: .list), for: "key")
        settings.setHomeRowVisibility("row", visible: false, profileID: "a")
        settings.updateInterface {
            $0.liveTVSectionByServer["plex:server"] = "guide"
            $0.themeMusicVolume = .low
        }

        #expect(settings.settings.interface.liveTVChannelSortByServer["plex:server"] == .name)
        #expect(settings.settings.interface.libraryBrowseByKey["key"]?.layout == .list)
        #expect(settings.settings.interface.homeRowsByProfile["a"] != nil)
        #expect(settings.settings.interface.liveTVSectionByServer["plex:server"] == "guide")
        #expect(settings.settings.interface.themeMusicVolume == .off)

        let copy = settings.settings.profileSettings["a"]?.interface
        #expect(copy?.liveTVSectionByServer.isEmpty == true)
        #expect(copy?.libraryBrowseByKey.isEmpty == true)
        #expect(copy?.homeRowsByProfile.isEmpty == true)
        #expect(copy?.themeMusicVolume == .low)

        #expect(settings.interface.liveTVSectionByServer["plex:server"] == "guide")
        #expect(settings.libraryBrowsePreferences(for: "key").layout == .list)

        settings.activeProfileID = "b"
        #expect(settings.interface.liveTVSectionByServer["plex:server"] == "guide")
        #expect(settings.liveTVChannelSort(server: server) == .name)
    }

    @Test func `downloads stay common`() {
        let settings = SettingsManager(userDefaults: defaults)
        settings.activeProfileID = "a"

        settings.setDownloadWiFiOnly(false)
        settings.activeProfileID = "b"

        #expect(settings.downloads.wifiOnly == false)
        #expect(!settings.hasOwnSettings(profileID: "a"))
    }

    @Test func `resetting a profile brings back the common values`() {
        let settings = SettingsManager(userDefaults: defaults)
        settings.activeProfileID = "a"
        settings.setSeekForwardSeconds(30)

        settings.resetSettings(profileID: "a")

        #expect(!settings.hasOwnSettings(profileID: "a"))
        #expect(settings.playback.seekForwardSeconds == PlaybackSettings().seekForwardSeconds)
    }

    @Test func `removing a profile removes its copy`() {
        let settings = SettingsManager(userDefaults: defaults)
        settings.activeProfileID = "a"
        settings.setSeekForwardSeconds(30)

        settings.removeSettings(profileID: "a")

        #expect(!SettingsManager(userDefaults: defaults).hasOwnSettings(profileID: "a"))
    }

    @Test func `profile copies are persisted`() {
        let settings = SettingsManager(userDefaults: defaults)
        settings.activeProfileID = "a"
        settings.setSubtitleFontSize(140)

        let reloaded = SettingsManager(userDefaults: defaults)
        #expect(reloaded.playback.subtitleFontSize == PlaybackSettings().subtitleFontSize)
        reloaded.activeProfileID = "a"
        #expect(reloaded.playback.subtitleFontSize == 140)
    }

    @Test func `settings saved before profile copies decode without any copy`() {
        let json = #"{"playback":{"subtitleFontSize":90},"interface":{"posterSize":"large"},"downloads":{}}"#
        defaults.set(Data(json.utf8), forKey: "strimr.settings")

        let settings = SettingsManager(userDefaults: defaults)
        settings.activeProfileID = "a"

        #expect(settings.settings.profileSettings.isEmpty)
        #expect(settings.playback.subtitleFontSize == 90)
        #expect(settings.interface.posterSize == .large)
    }

    /// A new field follows the profile only if it is a preference. Remembered state belongs in the shared list, and
    /// in `InterfaceSettings.adoptSharedFields`.
    @Test func `every interface field is classified as per profile or shared`() {
        let perProfile: Set = [
            "displayCollections", "displayPlaylists", "displayFavoritesTab", "displayDownloadsTab",
            "displayLiveTVTab", "displayExploreTab", "multiServerSearchEnabled", "groupsSearchResults",
            "spoilerProtection", "landscapeEpisodeArtwork", "portraitEpisodeArtwork", "libraryDefaultLayout",
            "posterSize", "themeMusicVolume", "showsTitleLogo", "showsCardLabels", "showsWatchStatusBadges",
            "continueWatchingAction", "mergesNextUpIntoContinueWatching", "homeHero", "homeHeroIncludesTrending",
            "heroSize", "tabBarPlacement", "startupScreen", "tintsLiveTVGuideCategories",
        ]
        let shared: Set = [
            "homeRowsByProfile", "librariesByProfile", "hiddenLibraryIds", "navigationLibraryIds",
            "homeRowsByScope", "libraryBrowseByKey", "liveTVSectionByServer", "liveTVChannelSortByServer",
        ]

        let fields = Set(Mirror(reflecting: InterfaceSettings()).children.compactMap(\.label))

        #expect(fields == perProfile.union(shared))
    }

    @Test func `an unreadable profile copy does not erase the others`() {
        let json = """
        {"playback":{},"interface":{},"downloads":{},"profileSettings":{
        "a":{"playback":{"seekForwardSeconds":30},"interface":{}},
        "b":{"playback":{"qualityPreset":"unknown"},"interface":{}}}}
        """
        defaults.set(Data(json.utf8), forKey: "strimr.settings")

        let settings = SettingsManager(userDefaults: defaults)

        #expect(settings.hasOwnSettings(profileID: "a"))
        #expect(!settings.hasOwnSettings(profileID: "b"))
        settings.activeProfileID = "a"
        #expect(settings.playback.seekForwardSeconds == 30)
    }

    @Test func `changing only shared fields does not create a profile copy`() {
        let settings = SettingsManager(userDefaults: defaults)
        settings.activeProfileID = "a"

        settings.updateInterface { $0.homeRowsByScope = [:] }
        settings.setLiveTVChannelSort(.name, server: server)
        settings.updateInterface { $0.liveTVSectionByServer["plex:server"] = "guide" }

        #expect(!settings.hasOwnSettings(profileID: "a"))
        #expect(settings.interface.liveTVSectionByServer["plex:server"] == "guide")
    }
}
