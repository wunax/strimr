import SwiftUI

@MainActor
struct SettingsPlaybackView: View {
    @Environment(SettingsManager.self) private var settingsManager
    @Environment(ServerRegistry.self) private var registry
    @Environment(SettingsNavigation.self) private var navigation

    private var viewModel: SettingsViewModel {
        SettingsViewModel(settingsManager: settingsManager)
    }

    /// Commercial markers come from DVR recordings in practice, so the setting stays hidden without Live TV.
    private var hasLiveTV: Bool {
        !registry.liveTVServices.isEmpty
    }

    var body: some View {
        SettingsList {
            externalPlayerSection

            Section("settings.playback.quality.section") {
                SettingsPicker(
                    "settings.playback.quality",
                    description: "settings.playback.quality.footer",
                    selection: viewModel.qualityPresetBinding,
                    options: Array(TranscodeQualityPreset.displayOrder),
                ) { preset in
                    Text(preset.title)
                }
                .settingsFocus("settings.playback.quality")

                SettingsPicker(
                    "settings.playback.readAhead",
                    description: "settings.playback.readAhead.footer",
                    selection: viewModel.readAheadBinding,
                    options: PlaybackReadAhead.allCases,
                ) { option in
                    Text(option.title)
                }
                .settingsFocus("settings.playback.readAhead")

                if hasLiveTV {
                    Toggle(isOn: viewModel.transcodeLiveTVBinding) {
                        SettingsRowLabel(
                            "settings.playback.transcodeLiveTV",
                            description: "settings.playback.transcodeLiveTV.footer",
                        )
                    }
                    .settingsFocus("settings.playback.transcodeLiveTV")
                }
            }

            Section("settings.playback.watching.section") {
                SettingsPicker(
                    "settings.playback.nextEpisodeAutoplay",
                    selection: viewModel.nextEpisodeAutoplayBinding,
                    options: Array(viewModel.nextEpisodeAutoplayOptions),
                ) { option in
                    Text(option.title)
                }
                .settingsFocus("settings.playback.nextEpisodeAutoplay")

                SettingsPicker(
                    "settings.playback.specialsOrder",
                    selection: viewModel.specialsOrderBinding,
                    options: SpecialsOrder.allCases,
                ) { option in
                    Text(option.title)
                }
                .settingsFocus("settings.playback.specialsOrder")

                SettingsPicker(
                    "settings.playback.defaultSpeed",
                    selection: viewModel.defaultPlaybackRateBinding,
                    options: PlaybackSpeedOptions.all.map(\.rate),
                ) { rate in
                    Text("player.settings.speed.value \(PlaybackSpeedOption(rate: rate).valueText)")
                }
                .settingsFocus("settings.playback.defaultSpeed")

                SettingsPicker(
                    "settings.playback.defaultSleepTimer",
                    selection: viewModel.defaultSleepTimerBinding,
                    options: viewModel.defaultSleepTimerOptions,
                ) { option in
                    Text(viewModel.defaultSleepTimerTitle(option))
                }
                .settingsFocus("settings.playback.defaultSleepTimer")
            }

            Section("settings.playback.skipping.title") {
                Toggle("settings.playback.autoSkipIntros", isOn: viewModel.autoSkipIntrosBinding)
                    .settingsFocus("settings.playback.autoSkipIntros")
                Toggle("settings.playback.autoSkipCredits", isOn: viewModel.autoSkipCreditsBinding)
                    .settingsFocus("settings.playback.autoSkipCredits")
                if hasLiveTV {
                    Toggle(isOn: viewModel.autoSkipCommercialsBinding) {
                        SettingsRowLabel(
                            "settings.playback.autoSkipCommercials",
                            description: "settings.playback.autoSkipCommercials.footer",
                        )
                    }
                    .settingsFocus("settings.playback.autoSkipCommercials")
                }
            }
        }
    }

    private var externalPlayerSection: some View {
        Section {
            Button {
                navigation.push("settings.playback.externalPlayer.title") {
                    ExternalPlayerOptionsView(viewModel: viewModel)
                }
            } label: {
                HStack(spacing: 20) {
                    Text("settings.playback.externalPlayer.title")
                    Spacer(minLength: 16)
                    Text(viewModel.title(for: viewModel.selectedExternalPlayerOption))
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.trailing)
                    Image(systemName: "chevron.right")
                        .font(.cardMetadata.weight(.semibold))
                        .foregroundStyle(.secondary)
                }
            }
            .settingsFocus("settings.playback.externalPlayer", isDefault: true)

            if let customPlayer = viewModel.customExternalPlayer {
                Button("settings.playback.externalPlayer.custom.edit") {
                    navigation.push("settings.playback.externalPlayer.custom.title") {
                        CustomExternalPlayerView(player: customPlayer) { player in
                            viewModel.saveCustomExternalPlayer(player)
                        }
                    }
                }
                .settingsFocus("settings.playback.externalPlayer.custom.edit")
            }
        } footer: {
            if let footer = viewModel.externalPlayerFooter {
                Text(footer)
            }
        }
    }
}
