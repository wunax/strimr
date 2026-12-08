import SwiftUI

@MainActor
struct SettingsAppearanceView: View {
    @Environment(SettingsManager.self) private var settingsManager

    var body: some View {
        List {
            Section("settings.appearance.posters.section") {
                Picker(
                    "settings.interface.posterSize",
                    selection: Binding(
                        get: { settingsManager.interface.posterSize },
                        set: { settingsManager.setPosterSize($0) },
                    ),
                ) {
                    ForEach(PosterSize.allCases, id: \.self) { option in
                        Text(option.title).tag(option)
                    }
                }
                .settingsDescription("settings.interface.posterSize.footer")

                Toggle(
                    "settings.interface.cardLabels",
                    isOn: Binding(
                        get: { settingsManager.interface.showsCardLabels },
                        set: { settingsManager.setShowsCardLabels($0) },
                    ),
                )
                .settingsDescription("settings.interface.cardLabels.footer")

                Toggle(
                    "settings.interface.watchStatusBadges",
                    isOn: Binding(
                        get: { settingsManager.interface.showsWatchStatusBadges },
                        set: { settingsManager.setShowsWatchStatusBadges($0) },
                    ),
                )
                .settingsDescription("settings.interface.watchStatusBadges.footer")
            }

            Section {
                Picker(
                    "settings.interface.spoilerProtection.title",
                    selection: Binding(
                        get: { settingsManager.interface.spoilerProtection },
                        set: { settingsManager.setSpoilerProtection($0) },
                    ),
                ) {
                    ForEach(SpoilerProtectionLevel.allCases, id: \.self) { level in
                        Text(level.title).tag(level)
                    }
                }
                .settingsDescription("settings.interface.spoilerProtection.description")

                Picker(
                    "settings.interface.seriesArtwork.landscape",
                    selection: Binding(
                        get: { settingsManager.interface.landscapeEpisodeArtwork },
                        set: { settingsManager.setLandscapeEpisodeArtwork($0) },
                    ),
                ) {
                    ForEach(LandscapeEpisodeArtwork.allCases, id: \.self) { artwork in
                        Text(artwork.title).tag(artwork)
                    }
                }
                Picker(
                    "settings.interface.seriesArtwork.portrait",
                    selection: Binding(
                        get: { settingsManager.interface.portraitEpisodeArtwork },
                        set: { settingsManager.setPortraitEpisodeArtwork($0) },
                    ),
                ) {
                    ForEach(PortraitEpisodeArtwork.allCases, id: \.self) { artwork in
                        Text(artwork.title).tag(artwork)
                    }
                }
            } header: {
                Text("settings.interface.seriesArtwork.title")
            } footer: {
                Text("settings.interface.seriesArtwork.description")
            }

            Section("settings.appearance.details.section") {
                Toggle(
                    "settings.interface.titleLogo",
                    isOn: Binding(
                        get: { settingsManager.interface.showsTitleLogo },
                        set: { settingsManager.setShowsTitleLogo($0) },
                    ),
                )
                .settingsDescription("settings.interface.titleLogo.footer")

                Picker(
                    "settings.interface.themeMusic",
                    selection: Binding(
                        get: { settingsManager.interface.themeMusicVolume },
                        set: { settingsManager.setThemeMusicVolume($0) },
                    ),
                ) {
                    ForEach(ThemeMusicVolume.allCases, id: \.self) { option in
                        Text(option.title).tag(option)
                    }
                }
                .settingsDescription("settings.interface.themeMusic.footer")
            }
        }
        .insetListStyle()
        .navigationTitle("settings.appearance.title")
    }
}
