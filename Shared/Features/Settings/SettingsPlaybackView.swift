import SwiftUI

@MainActor
struct SettingsPlaybackView: View {
    @Environment(SettingsManager.self) private var settingsManager
    @Environment(ServerRegistry.self) private var registry
    @State private var isEditingCustomPlayer = false

    private var viewModel: SettingsViewModel {
        SettingsViewModel(settingsManager: settingsManager)
    }

    /// Commercial markers come from DVR recordings in practice, so the setting stays hidden without Live TV.
    private var hasLiveTV: Bool {
        !registry.liveTVServices.isEmpty
    }

    var body: some View {
        List {
            externalPlayerSection

            Section("settings.playback.quality.section") {
                Picker("settings.playback.quality", selection: viewModel.qualityPresetBinding) {
                    ForEach(TranscodeQualityPreset.displayOrder) { preset in
                        Text(preset.title).tag(preset)
                    }
                }
                .settingsDescription("settings.playback.quality.footer")

                Picker("settings.playback.readAhead", selection: viewModel.readAheadBinding) {
                    ForEach(PlaybackReadAhead.allCases) { option in
                        Text(option.title).tag(option)
                    }
                }
                .settingsDescription("settings.playback.readAhead.footer")

                if hasLiveTV {
                    Toggle("settings.playback.transcodeLiveTV", isOn: viewModel.transcodeLiveTVBinding)
                        .settingsDescription("settings.playback.transcodeLiveTV.footer")
                }
            }

            Section("settings.playback.watching.section") {
                Picker(
                    "settings.playback.nextEpisodeAutoplay",
                    selection: viewModel.nextEpisodeAutoplayBinding,
                ) {
                    ForEach(viewModel.nextEpisodeAutoplayOptions, id: \.self) { option in
                        Text(option.title).tag(option)
                    }
                }

                Picker("settings.playback.specialsOrder", selection: viewModel.specialsOrderBinding) {
                    ForEach(SpecialsOrder.allCases, id: \.self) { option in
                        Text(option.title).tag(option)
                    }
                }

                Picker("settings.playback.defaultSpeed", selection: viewModel.defaultPlaybackRateBinding) {
                    ForEach(PlaybackSpeedOptions.all) { option in
                        Text("player.settings.speed.value \(option.valueText)").tag(option.rate)
                    }
                }

                Picker("settings.playback.defaultSleepTimer", selection: viewModel.defaultSleepTimerBinding) {
                    ForEach(viewModel.defaultSleepTimerOptions, id: \.self) { option in
                        Text(viewModel.defaultSleepTimerTitle(option)).tag(option)
                    }
                }
            }

            Section("settings.playback.skipping.title") {
                Toggle("settings.playback.autoSkipIntros", isOn: viewModel.autoSkipIntrosBinding)
                Toggle("settings.playback.autoSkipCredits", isOn: viewModel.autoSkipCreditsBinding)
                if hasLiveTV {
                    Toggle("settings.playback.autoSkipCommercials", isOn: viewModel.autoSkipCommercialsBinding)
                        .settingsDescription("settings.playback.autoSkipCommercials.footer")
                }
            }

            #if os(iOS)
                Section("settings.playback.device.section") {
                    if UIDevice.current.userInterfaceIdiom == .phone {
                        Toggle("settings.playback.autoRotateVideo", isOn: viewModel.autoRotateVideoBinding)
                            .settingsDescription("settings.playback.autoRotateVideo.description")
                    }

                    Toggle("settings.playback.pictureInPicture", isOn: viewModel.pictureInPictureBinding)
                        .settingsDescription("settings.playback.pictureInPicture.description")

                    Toggle("settings.playback.backgroundAudio", isOn: viewModel.backgroundAudioBinding)
                        .settingsDescription("settings.playback.backgroundAudio.description")
                }
            #endif
        }
        .insetListStyle()
        .navigationTitle("settings.playback.title")
        #if os(macOS)
            .sheet(isPresented: $isEditingCustomPlayer) {
                customExternalPlayerEditor
            }
        #else
            .navigationDestination(isPresented: $isEditingCustomPlayer) {
                customExternalPlayerEditor
            }
        #endif
    }

    private var customExternalPlayerEditor: some View {
        CustomExternalPlayerView(player: viewModel.customExternalPlayer) { player in
            viewModel.saveCustomExternalPlayer(player)
        }
    }

    private var externalPlayerSection: some View {
        Section {
            Picker("settings.playback.externalPlayer.title", selection: externalPlayerBinding) {
                ForEach(viewModel.externalPlayerOptions) { option in
                    Text(viewModel.title(for: option)).tag(option)
                }
            }

            if viewModel.customExternalPlayer != nil {
                Button("settings.playback.externalPlayer.custom.edit") {
                    isEditingCustomPlayer = true
                }
            }
        } footer: {
            if let footer = viewModel.externalPlayerFooter {
                Text(footer)
            }
        }
    }

    private var externalPlayerBinding: Binding<ExternalPlayerOption> {
        Binding(
            get: { viewModel.selectedExternalPlayerOption },
            set: { option in
                if !viewModel.selectExternalPlayer(option) {
                    isEditingCustomPlayer = true
                }
            },
        )
    }
}
