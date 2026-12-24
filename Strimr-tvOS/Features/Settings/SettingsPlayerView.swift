import SwiftUI

@MainActor
struct SettingsPlayerView: View {
    @Environment(SettingsManager.self) private var settingsManager

    private var viewModel: SettingsViewModel {
        SettingsViewModel(settingsManager: settingsManager)
    }

    var body: some View {
        SettingsList {
            Section("settings.playback.remote.title") {
                SettingsPicker(
                    "settings.playback.rewind",
                    selection: viewModel.rewindBinding,
                    options: Array(viewModel.seekOptions),
                ) { seconds in
                    Text("settings.playback.seconds \(seconds)")
                }
                .settingsFocus("settings.playback.rewind", isDefault: true)

                SettingsPicker(
                    "settings.playback.fastForward",
                    selection: viewModel.fastForwardBinding,
                    options: Array(viewModel.seekOptions),
                ) { seconds in
                    Text("settings.playback.seconds \(seconds)")
                }
                .settingsFocus("settings.playback.fastForward")

                SettingsPicker(
                    "settings.playback.centerClick",
                    selection: viewModel.centerClickActionBinding,
                    options: PlayerCenterClickAction.allCases,
                ) { action in
                    Text(action.title)
                }
                .settingsFocus("settings.playback.centerClick")

                SettingsPicker(
                    "settings.playback.holdToSpeed",
                    description: "settings.playback.holdToSpeed.description",
                    selection: viewModel.holdToSpeedRateBinding,
                    options: PlaybackSpeedOptions.fasterThanNormal.map(\.rate),
                ) { rate in
                    Text("player.settings.speed.value \(PlaybackSpeedOption(rate: rate).valueText)")
                }
                .settingsFocus("settings.playback.holdToSpeed")
            }

            Section("settings.playback.timeline.title") {
                Toggle(
                    "settings.playback.showChaptersOnTimeline",
                    isOn: viewModel.showChaptersOnTimelineBinding,
                )
                .settingsFocus("settings.playback.showChaptersOnTimeline")
                Toggle(
                    "settings.playback.showSkipSegmentsOnTimeline",
                    isOn: viewModel.showSkipSegmentsOnTimelineBinding,
                )
                .settingsFocus("settings.playback.showSkipSegmentsOnTimeline")
                Toggle(
                    "settings.playback.showEndsAtTime",
                    isOn: viewModel.showEndsAtTimeBinding,
                )
                .settingsFocus("settings.playback.showEndsAtTime")
                Toggle(isOn: viewModel.showScrubThumbnailPreviewsBinding) {
                    SettingsRowLabel(
                        "settings.playback.scrubThumbnails",
                        description: "settings.playback.scrubThumbnails.description",
                    )
                }
                .settingsFocus("settings.playback.scrubThumbnails")
                Toggle(isOn: viewModel.generateMissingScrubThumbnailPreviewsBinding) {
                    SettingsRowLabel(
                        "settings.playback.generateMissingScrubThumbnails",
                        description: "settings.playback.generateMissingScrubThumbnails.description",
                    )
                }
                .settingsFocus("settings.playback.generateMissingScrubThumbnails")
                .disabled(!viewModel.showsScrubThumbnailPreviews)
            }

            Section("settings.playback.overlay.title") {
                Toggle(
                    "settings.playback.showClock",
                    isOn: viewModel.showClockBinding,
                )
                .settingsFocus("settings.playback.showClock")
                Toggle(isOn: viewModel.showInfoWhenPausedBinding) {
                    SettingsRowLabel(
                        "settings.playback.showInfoWhenPaused",
                        description: "settings.playback.showInfoWhenPaused.description",
                    )
                }
                .settingsFocus("settings.playback.showInfoWhenPaused")
            }
        }
    }
}
