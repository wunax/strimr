import SwiftUI

struct SpeedBoostIndicator: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let rate: Float?

    var body: some View {
        ZStack {
            if let rate {
                PlayerFeedbackView(
                    message: String(
                        localized: "player.settings.speed.value \(PlaybackSpeedOption(rate: rate).valueText)",
                    ),
                    systemImage: "forward.fill",
                )
                .transition(.opacity)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .allowsHitTesting(false)
        .animation(Motion.animation(Motion.crossfade, reduceMotion: reduceMotion), value: rate)
    }
}
