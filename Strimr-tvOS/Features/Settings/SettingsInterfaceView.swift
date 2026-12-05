import SwiftUI

@MainActor
struct SettingsInterfaceView: View {
    @Environment(SessionManager.self) private var sessionManager
    @Environment(ExploreSourceRegistry.self) private var exploreRegistry
    let settingsManager: SettingsManager
    let libraryStore: LibraryStore

    var body: some View {
        SettingsList {
            Section {
                SettingsLink("settings.interface.homeRows.title") {
                    HomeRowsSettingsView(
                        sessionManager: sessionManager,
                        settingsManager: settingsManager,
                    )
                }
                .settingsFocus("homeRows", isDefault: true)
                SettingsPicker(
                    "settings.interface.continueWatchingAction",
                    selection: Binding(
                        get: { settingsManager.interface.continueWatchingAction },
                        set: { settingsManager.setContinueWatchingAction($0) },
                    ),
                    options: Array(ContinueWatchingAction.allCases),
                ) { action in
                    Text(action.title)
                }
                .settingsFocus("continueWatchingAction")
                Toggle(
                    "settings.interface.mergeNextUp",
                    isOn: Binding(
                        get: { settingsManager.interface.mergesNextUpIntoContinueWatching },
                        set: { settingsManager.setMergesNextUpIntoContinueWatching($0) },
                    ),
                )
                .settingsFocus("settings.interface.mergeNextUp")
            } header: {
                Text("settings.interface.homeRows.section")
            } footer: {
                Text("settings.interface.mergeNextUp.footer")
            }

            Section {
                Toggle(
                    "settings.interface.displayCollections",
                    isOn: Binding(
                        get: { settingsManager.interface.displayCollections },
                        set: { settingsManager.setDisplayCollections($0) },
                    ),
                )
                .settingsFocus("settings.interface.displayCollections")
                Toggle(
                    "settings.interface.displayPlaylists",
                    isOn: Binding(
                        get: { settingsManager.interface.displayPlaylists },
                        set: { settingsManager.setDisplayPlaylists($0) },
                    ),
                )
                .settingsFocus("settings.interface.displayPlaylists")
            }

            Section {
                SettingsPicker(
                    "settings.interface.tabBarPlacement",
                    selection: Binding(
                        get: { settingsManager.interface.tabBarPlacement },
                        set: { settingsManager.setTabBarPlacement($0) },
                    ),
                    options: Array(TabBarPlacement.allCases),
                ) { placement in
                    Text(placement.title)
                }
                .settingsFocus("tabBarPlacement")
                SettingsPicker(
                    "settings.interface.startupScreen",
                    selection: Binding(
                        get: { settingsManager.interface.startupScreen },
                        set: { settingsManager.setStartupScreen($0) },
                    ),
                    options: StartupScreen.selectableCases,
                ) { screen in
                    Text(screen.title)
                }
                .settingsFocus("startupScreen")
                Toggle(
                    "settings.interface.displayFavoritesTab",
                    isOn: Binding(
                        get: { settingsManager.interface.displayFavoritesTab },
                        set: { settingsManager.setDisplayFavoritesTab($0) },
                    ),
                )
                .settingsFocus("settings.interface.displayFavoritesTab")
                if exploreRegistry.hasConnectedSources {
                    Toggle(
                        "settings.interface.displayExploreTab",
                        isOn: Binding(
                            get: { settingsManager.interface.displayExploreTab },
                            set: { settingsManager.setDisplayExploreTab($0) },
                        ),
                    )
                    .settingsFocus("settings.interface.displayExploreTab")
                }
                Toggle(
                    "settings.interface.displayLiveTVTab",
                    isOn: Binding(
                        get: { settingsManager.interface.displayLiveTVTab },
                        set: { settingsManager.setDisplayLiveTVTab($0) },
                    ),
                )
                .settingsFocus("settings.interface.displayLiveTVTab")
                if settingsManager.interface.displayLiveTVTab {
                    Toggle(
                        "settings.interface.liveTVGuideCategoryTint",
                        isOn: Binding(
                            get: { settingsManager.interface.tintsLiveTVGuideCategories },
                            set: { settingsManager.setTintsLiveTVGuideCategories($0) },
                        ),
                    )
                    .settingsFocus("settings.interface.liveTVGuideCategoryTint")
                }
            } header: {
                Text("settings.interface.tabs.section")
            }

            Section {
                SettingsPicker(
                    "settings.interface.spoilerProtection.title",
                    selection: Binding(
                        get: { settingsManager.interface.spoilerProtection },
                        set: { settingsManager.setSpoilerProtection($0) },
                    ),
                    options: Array(SpoilerProtectionLevel.allCases),
                ) { level in
                    Text(level.title)
                }
                .settingsFocus("spoilerProtection")
            } footer: {
                Text("settings.interface.spoilerProtection.description")
            }

            Section {
                SettingsPicker(
                    "settings.interface.seriesArtwork.landscape",
                    selection: Binding(
                        get: { settingsManager.interface.landscapeEpisodeArtwork },
                        set: { settingsManager.setLandscapeEpisodeArtwork($0) },
                    ),
                    options: Array(LandscapeEpisodeArtwork.allCases),
                ) { artwork in
                    Text(artwork.title)
                }
                .settingsFocus("landscapeEpisodeArtwork")
                SettingsPicker(
                    "settings.interface.seriesArtwork.portrait",
                    selection: Binding(
                        get: { settingsManager.interface.portraitEpisodeArtwork },
                        set: { settingsManager.setPortraitEpisodeArtwork($0) },
                    ),
                    options: Array(PortraitEpisodeArtwork.allCases),
                ) { artwork in
                    Text(artwork.title)
                }
                .settingsFocus("portraitEpisodeArtwork")
                Toggle(
                    "settings.interface.combineRecentlyAddedEpisodes",
                    isOn: Binding(
                        get: { settingsManager.interface.combinesRecentlyAddedEpisodes },
                        set: { settingsManager.setCombinesRecentlyAddedEpisodes($0) },
                    ),
                )
                .settingsFocus("settings.interface.combineRecentlyAddedEpisodes")
                Toggle(
                    "settings.interface.hideWatchedRecentlyAddedEpisodes",
                    isOn: Binding(
                        get: { settingsManager.interface.hidesWatchedRecentlyAddedEpisodes },
                        set: { settingsManager.setHidesWatchedRecentlyAddedEpisodes($0) },
                    ),
                )
                .settingsFocus("settings.interface.hideWatchedRecentlyAddedEpisodes")
            } header: {
                Text("settings.interface.seriesArtwork.title")
            } footer: {
                VStack(alignment: .leading) {
                    Text("settings.interface.seriesArtwork.description")
                    Text("settings.interface.recentlyAddedEpisodes.footer")
                }
            }

            Section {
                Toggle(
                    "settings.interface.titleLogo",
                    isOn: Binding(
                        get: { settingsManager.interface.showsTitleLogo },
                        set: { settingsManager.setShowsTitleLogo($0) },
                    ),
                )
                .settingsFocus("settings.interface.titleLogo")
            } footer: {
                Text("settings.interface.titleLogo.footer")
            }

            Section {
                Toggle(
                    "settings.interface.cardLabels",
                    isOn: Binding(
                        get: { settingsManager.interface.showsCardLabels },
                        set: { settingsManager.setShowsCardLabels($0) },
                    ),
                )
                .settingsFocus("settings.interface.cardLabels")
            } footer: {
                Text("settings.interface.cardLabels.footer")
            }

            Section {
                SettingsPicker(
                    "settings.interface.posterSize",
                    selection: Binding(
                        get: { settingsManager.interface.posterSize },
                        set: { settingsManager.setPosterSize($0) },
                    ),
                    options: Array(PosterSize.allCases),
                ) { option in
                    Text(option.title)
                }
                .settingsFocus("posterSize")
            } footer: {
                Text("settings.interface.posterSize.footer")
            }

            Section {
                SettingsPicker(
                    "settings.interface.themeMusic",
                    selection: Binding(
                        get: { settingsManager.interface.themeMusicVolume },
                        set: { settingsManager.setThemeMusicVolume($0) },
                    ),
                    options: Array(ThemeMusicVolume.allCases),
                ) { option in
                    Text(option.title)
                }
                .settingsFocus("themeMusic")
            } footer: {
                Text("settings.interface.themeMusic.footer")
            }

            Section {
                SettingsLink("settings.interface.manageLibraries") {
                    LibrariesSettingsView(
                        settingsManager: settingsManager,
                        libraryStore: libraryStore,
                    )
                }
                .settingsFocus("manageLibraries")
                SettingsPicker(
                    "settings.interface.libraries.defaultLayout",
                    selection: Binding(
                        get: { settingsManager.interface.libraryDefaultLayout },
                        set: { settingsManager.setLibraryDefaultLayout($0) },
                    ),
                    options: Array(LibraryDefaultLayout.allCases),
                ) { option in
                    Text(option.title)
                }
                .settingsFocus("libraryDefaultLayout")
                Button("settings.interface.libraries.resetLayouts \(settingsManager.customLibraryLayoutCount)") {
                    settingsManager.resetLibraryLayouts()
                }
                .disabled(settingsManager.customLibraryLayoutCount == 0)
                .settingsFocus("resetLibraryLayouts")
            } header: {
                Text("settings.interface.libraries.section")
            } footer: {
                Text("settings.interface.libraries.footer")
            }
        }
    }
}
