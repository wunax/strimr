import SwiftUI

@MainActor
struct SettingsAppearanceView: View {
    @Environment(SettingsManager.self) private var settingsManager

    var body: some View {
        SettingsList {
            Section("settings.appearance.posters.section") {
                SettingsPicker(
                    "settings.interface.posterSize",
                    description: "settings.interface.posterSize.footer",
                    selection: Binding(
                        get: { settingsManager.interface.posterSize },
                        set: { settingsManager.setPosterSize($0) },
                    ),
                    options: Array(PosterSize.allCases),
                ) { option in
                    Text(option.title)
                }
                .settingsFocus("posterSize", isDefault: true)

                Toggle(
                    isOn: Binding(
                        get: { settingsManager.interface.showsCardLabels },
                        set: { settingsManager.setShowsCardLabels($0) },
                    ),
                ) {
                    SettingsRowLabel(
                        "settings.interface.cardLabels",
                        description: "settings.interface.cardLabels.footer",
                    )
                }
                .settingsFocus("settings.interface.cardLabels")

                Toggle(
                    isOn: Binding(
                        get: { settingsManager.interface.showsWatchStatusBadges },
                        set: { settingsManager.setShowsWatchStatusBadges($0) },
                    ),
                ) {
                    SettingsRowLabel(
                        "settings.interface.watchStatusBadges",
                        description: "settings.interface.watchStatusBadges.footer",
                    )
                }
                .settingsFocus("settings.interface.watchStatusBadges")
            }

            Section {
                SettingsPicker(
                    "settings.interface.spoilerProtection.title",
                    description: "settings.interface.spoilerProtection.description",
                    selection: Binding(
                        get: { settingsManager.interface.spoilerProtection },
                        set: { settingsManager.setSpoilerProtection($0) },
                    ),
                    options: Array(SpoilerProtectionLevel.allCases),
                ) { level in
                    Text(level.title)
                }
                .settingsFocus("spoilerProtection")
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
            } header: {
                Text("settings.interface.seriesArtwork.title")
            } footer: {
                Text("settings.interface.seriesArtwork.description")
            }

            Section("settings.appearance.details.section") {
                Toggle(
                    isOn: Binding(
                        get: { settingsManager.interface.showsTitleLogo },
                        set: { settingsManager.setShowsTitleLogo($0) },
                    ),
                ) {
                    SettingsRowLabel(
                        "settings.interface.titleLogo",
                        description: "settings.interface.titleLogo.footer",
                    )
                }
                .settingsFocus("settings.interface.titleLogo")
                SettingsPicker(
                    "settings.interface.themeMusic",
                    description: "settings.interface.themeMusic.footer",
                    selection: Binding(
                        get: { settingsManager.interface.themeMusicVolume },
                        set: { settingsManager.setThemeMusicVolume($0) },
                    ),
                    options: Array(ThemeMusicVolume.allCases),
                ) { option in
                    Text(option.title)
                }
                .settingsFocus("themeMusic")
            }
        }
    }
}
