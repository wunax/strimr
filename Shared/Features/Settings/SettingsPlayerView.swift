import SwiftUI

@MainActor
struct SettingsPlayerView: View {
    @Environment(SettingsManager.self) private var settingsManager

    private var viewModel: SettingsViewModel {
        SettingsViewModel(settingsManager: settingsManager)
    }

    var body: some View {
        List {
            Section {
                Picker("settings.playback.rewind", selection: viewModel.rewindBinding) {
                    ForEach(viewModel.seekOptions, id: \.self) { seconds in
                        Text("settings.playback.seconds \(seconds)").tag(seconds)
                    }
                }

                Picker("settings.playback.fastForward", selection: viewModel.fastForwardBinding) {
                    ForEach(viewModel.seekOptions, id: \.self) { seconds in
                        Text("settings.playback.seconds \(seconds)").tag(seconds)
                    }
                }

                #if os(iOS)
                    Picker("settings.playback.holdToSpeed", selection: viewModel.holdToSpeedRateBinding) {
                        ForEach(PlaybackSpeedOptions.fasterThanNormal) { option in
                            Text("player.settings.speed.value \(option.valueText)").tag(option.rate)
                        }
                    }
                    .settingsDescription("settings.playback.holdToSpeed.description")

                    Toggle("settings.playback.doubleTapToSeek", isOn: viewModel.doubleTapToSeekBinding)
                        .settingsDescription("settings.playback.doubleTapToSeek.description")

                    Toggle(
                        "settings.playback.swipeForBrightnessAndVolume",
                        isOn: viewModel.swipeForBrightnessAndVolumeBinding,
                    )
                    .settingsDescription("settings.playback.swipeForBrightnessAndVolume.description")
                #endif
            }

            Section("settings.playback.timeline.title") {
                Toggle(
                    "settings.playback.showChaptersOnTimeline",
                    isOn: viewModel.showChaptersOnTimelineBinding,
                )
                Toggle(
                    "settings.playback.showSkipSegmentsOnTimeline",
                    isOn: viewModel.showSkipSegmentsOnTimelineBinding,
                )
                Toggle(
                    "settings.playback.showEndsAtTime",
                    isOn: viewModel.showEndsAtTimeBinding,
                )
                Toggle(
                    "settings.playback.scrubThumbnails",
                    isOn: viewModel.showScrubThumbnailPreviewsBinding,
                )
                .settingsDescription("settings.playback.scrubThumbnails.description")
                Toggle(
                    "settings.playback.generateMissingScrubThumbnails",
                    isOn: viewModel.generateMissingScrubThumbnailPreviewsBinding,
                )
                .settingsDescription("settings.playback.generateMissingScrubThumbnails.description")
                .disabled(!viewModel.showsScrubThumbnailPreviews)
            }

            Section("settings.playback.overlay.title") {
                Toggle(
                    "settings.playback.showInfoWhenPaused",
                    isOn: viewModel.showInfoWhenPausedBinding,
                )
                .settingsDescription("settings.playback.showInfoWhenPaused.description")
            }
        }
        .insetListStyle()
        .navigationTitle("settings.player.title")
    }
}
