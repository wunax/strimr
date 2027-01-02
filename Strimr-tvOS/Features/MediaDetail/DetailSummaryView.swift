import SwiftUI

/// The whole summary of a title, opened from the cut-off one in the hero.
struct DetailSummaryView: View {
    let media: MediaItem
    let logoPath: String?

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ZStack {
            MediaHeroBackgroundView(media: media)
            Color.black.opacity(0.6)
                .ignoresSafeArea()

            VStack(alignment: .leading, spacing: 32) {
                header
                ReadingText(text: media.summary ?? "")
            }
            .frame(maxWidth: 1200, alignment: .leading)
            .padding(.vertical, 80)
        }
        .onExitCommand { dismiss() }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 12) {
            TitleLogoView(media: media, logoPath: logoPath, maxSize: LayoutMetrics.heroLogoMaxSize)
            if let secondary = media.secondaryLabel, media.type != .movie, media.type != .series {
                Text(secondary)
                    .font(.facts.weight(.semibold))
                    .foregroundStyle(.textPrimary)
                    .lineLimit(1)
            }
            MediaFactsLine(facts: MediaFactsFormatter.facts(for: media))
        }
    }
}
