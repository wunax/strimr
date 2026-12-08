import SwiftUI

@MainActor
struct SettingsHomeNavigationView: View {
    @Environment(SessionManager.self) private var sessionManager
    @Environment(SettingsManager.self) private var settingsManager
    @Environment(LibraryStore.self) private var libraryStore
    @Environment(ExploreSourceRegistry.self) private var exploreRegistry

    var body: some View {
        SettingsList {
            Section("settings.interface.homeRows.section") {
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
                    isOn: Binding(
                        get: { settingsManager.interface.mergesNextUpIntoContinueWatching },
                        set: { settingsManager.setMergesNextUpIntoContinueWatching($0) },
                    ),
                ) {
                    SettingsRowLabel(
                        "settings.interface.mergeNextUp",
                        description: "settings.interface.mergeNextUp.footer",
                    )
                }
                .settingsFocus("settings.interface.mergeNextUp")
            }

            Section("settings.interface.tabs.section") {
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
            }

            Section {
                SettingsLink("settings.interface.manageLibraries") {
                    LibrariesSettingsView(
                        settingsManager: settingsManager,
                        libraryStore: libraryStore,
                    )
                }
                .settingsFocus("manageLibraries")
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
