import SwiftUI

/// One review in full. Spoilers show right away: opening the review was the choice to read them.
struct ReviewDetailView: View {
    @Environment(\.dismiss) private var dismiss

    let review: MediaReview

    var body: some View {
        VStack(alignment: .leading, spacing: 40) {
            ReviewDetailHeader(review: review)
            ReviewReadingText(text: review.message)
            // A text short enough to need no scrolling leaves nothing else to focus.
            Button("common.actions.done") { dismiss() }
                .actionButtonStyle(.primary)
        }
        .frame(maxWidth: 1200, maxHeight: .infinity, alignment: .leading)
        .frame(maxWidth: .infinity)
        .padding(.vertical, 40)
        .onExitCommand { dismiss() }
    }
}

/// The text of a review. One too long for the space turns into pieces that take focus, so the remote scrolls it.
struct ReviewReadingText: View {
    let text: String

    var body: some View {
        ViewThatFits(in: .vertical) {
            Text(verbatim: text)
                .reviewReadingStyle()
                .fixedSize(horizontal: false, vertical: true)

            ScrollView {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(Array(ReviewTextChunks.split(text).enumerated()), id: \.offset) { _, chunk in
                        ReviewTextChunk(text: chunk)
                    }
                }
            }
            .scrollIndicators(.hidden)
            // Lines the text up with the header; the highlight of a piece reaches past it.
            .padding(.horizontal, -ReviewTextChunk.highlightInset)
            .focusSection()
        }
    }
}

private struct ReviewTextChunk: View {
    static let highlightInset: CGFloat = 20

    @FocusState private var isFocused: Bool
    let text: String

    var body: some View {
        Text(verbatim: text)
            .reviewReadingStyle()
            .padding(.horizontal, Self.highlightInset)
            .padding(.vertical, 12)
            .background(
                isFocused ? Color.surfaceSubtle : .clear,
                in: RoundedRectangle(cornerRadius: LayoutMetrics.tileCornerRadius, style: .continuous),
            )
            .animation(Motion.focus, value: isFocused)
            .focusable()
            .focused($isFocused)
            .focusEffectDisabled()
    }
}

private extension View {
    func reviewReadingStyle() -> some View {
        font(.system(size: 30))
            .foregroundStyle(.textPrimary.opacity(0.9))
            .lineSpacing(8)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}
