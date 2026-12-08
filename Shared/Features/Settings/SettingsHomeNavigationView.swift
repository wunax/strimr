import SwiftUI

@MainActor
struct SettingsHomeNavigationView: View {
    @Environment(SessionManager.self) private var sessionManager
    @Environment(SettingsManager.self) private var settingsManager
    @Environment(LibraryStore.self) private var libraryStore
    @Environment(ExploreSourceRegistry.self) private var exploreRegistry

    var body: some View {
        List {
            Section("settings.interface.homeRows.section") {
                NavigationLink("settings.interface.homeRows.title") {
                    HomeRowsSettingsView(
                        sessionManager: sessionManager,
                        settingsManager: settingsManager,
                    )
                }
                Picker(
                    "settings.interface.continueWatchingAction",
                    selection: Binding(
                        get: { settingsManager.interface.continueWatchingAction },
                        set: { settingsManager.setContinueWatchingAction($0) },
                    ),
                ) {
                    ForEach(ContinueWatchingAction.allCases, id: \.self) { action in
                        Text(action.title).tag(action)
                    }
                }
                Toggle(
                    "settings.interface.mergeNextUp",
                    isOn: Binding(
                        get: { settingsManager.interface.mergesNextUpIntoContinueWatching },
                        set: { settingsManager.setMergesNextUpIntoContinueWatching($0) },
                    ),
                )
                .settingsDescription("settings.interface.mergeNextUp.footer")
            }

            Section("settings.interface.tabs.section") {
                Picker(
                    "settings.interface.startupScreen",
                    selection: Binding(
                        get: { settingsManager.interface.startupScreen },
                        set: { settingsManager.setStartupScreen($0) },
                    ),
                ) {
                    ForEach(StartupScreen.selectableCases, id: \.self) { screen in
                        Text(screen.title).tag(screen)
                    }
                }
                #if os(iOS)
                    Toggle(
                        "settings.interface.displayFavoritesTab",
                        isOn: Binding(
                            get: { settingsManager.interface.displayFavoritesTab },
                            set: { settingsManager.setDisplayFavoritesTab($0) },
                        ),
                    )
                    Toggle(
                        "settings.interface.displayDownloadsTab",
                        isOn: Binding(
                            get: { settingsManager.interface.displayDownloadsTab },
                            set: { settingsManager.setDisplayDownloadsTab($0) },
                        ),
                    )
                #endif
                if exploreRegistry.hasConnectedSources {
                    Toggle(
                        "settings.interface.displayExploreTab",
                        isOn: Binding(
                            get: { settingsManager.interface.displayExploreTab },
                            set: { settingsManager.setDisplayExploreTab($0) },
                        ),
                    )
                }
                Toggle(
                    "settings.interface.displayLiveTVTab",
                    isOn: Binding(
                        get: { settingsManager.interface.displayLiveTVTab },
                        set: { settingsManager.setDisplayLiveTVTab($0) },
                    ),
                )
                if settingsManager.interface.displayLiveTVTab {
                    Toggle(
                        "settings.interface.liveTVGuideCategoryTint",
                        isOn: Binding(
                            get: { settingsManager.interface.tintsLiveTVGuideCategories },
                            set: { settingsManager.setTintsLiveTVGuideCategories($0) },
                        ),
                    )
                }
            }

            Section {
                NavigationLink("settings.interface.manageLibraries") {
                    LibrariesSettingsView(
                        settingsManager: settingsManager,
                        libraryStore: libraryStore,
                    )
                }
                Toggle(
                    "settings.interface.displayCollections",
                    isOn: Binding(
                        get: { settingsManager.interface.displayCollections },
                        set: { settingsManager.setDisplayCollections($0) },
                    ),
                )
                Toggle(
                    "settings.interface.displayPlaylists",
                    isOn: Binding(
                        get: { settingsManager.interface.displayPlaylists },
                        set: { settingsManager.setDisplayPlaylists($0) },
                    ),
                )
                Picker(
                    "settings.interface.libraries.defaultLayout",
                    selection: Binding(
                        get: { settingsManager.interface.libraryDefaultLayout },
                        set: { settingsManager.setLibraryDefaultLayout($0) },
                    ),
                ) {
                    ForEach(LibraryDefaultLayout.allCases, id: \.self) { option in
                        Text(option.title).tag(option)
                    }
                }
                Button("settings.interface.libraries.resetLayouts \(settingsManager.customLibraryLayoutCount)") {
                    settingsManager.resetLibraryLayouts()
                }
                .disabled(settingsManager.customLibraryLayoutCount == 0)
            } header: {
                Text("settings.interface.libraries.section")
            } footer: {
                Text("settings.interface.libraries.footer")
            }

            Section("settings.homeNavigation.search.section") {
                Toggle(
                    "settings.interface.groupSearchResults",
                    isOn: Binding(
                        get: { settingsManager.interface.groupsSearchResults },
                        set: { settingsManager.setGroupsSearchResults($0) },
                    ),
                )
                .settingsDescription("settings.interface.groupSearchResults.footer")
            }
        }
        .insetListStyle()
        .navigationTitle("settings.homeNavigation.title")
    }
}
