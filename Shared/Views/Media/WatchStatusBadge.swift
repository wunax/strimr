import SwiftUI

struct WatchStatusBadge: View {
    @Environment(SettingsManager.self) private var settingsManager
    let media: MediaDisplayItem
    /// Episodes added together, shown in place of the unwatched count until the item is watched.
    var newEpisodeCount: Int?

    var body: some View {
        if !settingsManager.interface.showsWatchStatusBadges {
            EmptyView()
        } else if let newEpisodeCount, !media.isFullyWatched {
            Text("home.newEpisodes.badge \(newEpisodeCount)")
                .padding(.horizontal, 8)
                .padding(.vertical, 6)
                .background(.badgeBackground, in: Capsule(style: .continuous))
                .badgeStyle()
                .accessibilityLabel(Text("home.newEpisodes.accessibilityLabel \(newEpisodeCount)"))
        } else if let remaining = media.remainingUnwatchedLeaves {
            Text("\(remaining)")
                .padding(.horizontal, 8)
                .padding(.vertical, 6)
                .background(.badgeBackground, in: Capsule(style: .continuous))
                .badgeStyle()
        } else if media.isFullyWatched {
            Image(systemName: "checkmark")
                .padding(6)
                .background(.badgeBackground, in: Circle())
                .badgeStyle()
        }
    }
}

private extension View {
    func badgeStyle() -> some View {
        font(.badge)
            .foregroundStyle(.textPrimary)
            .shadow(color: .black.opacity(0.25), radius: 8, y: 3)
            .padding(8)
    }
}
