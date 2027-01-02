import SwiftUI

/// A long text on a full-screen page: it takes the height it needs, and scrolls with the remote once that is more than
/// the screen has.
struct ReadingText: View {
    let text: String

    @State private var scrollPosition = ScrollPosition(edge: .top)
    @State private var scrollOffset: CGFloat = 0
    @State private var maxScrollOffset: CGFloat = 0

    private let scrollStep: CGFloat = 240

    var body: some View {
        // Short texts sit centered with what is above them; only long ones get a scrolling area.
        ViewThatFits(in: .vertical) {
            content
            scrollingContent
        }
    }

    private var content: some View {
        Text(text)
            .font(.bodyText)
            .foregroundStyle(.textPrimary.opacity(0.85))
            .lineSpacing(6)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// Plain text has nothing to move focus to, so the remote scrolls it directly.
    private var scrollingContent: some View {
        ScrollView {
            content
        }
        .scrollPosition($scrollPosition)
        .onScrollGeometryChange(for: CGFloat.self) { geometry in
            max(0, geometry.contentSize.height - geometry.containerSize.height)
        } action: { _, maxOffset in
            maxScrollOffset = maxOffset
        }
        .focusable()
        .focusEffectDisabled()
        .onMoveCommand(perform: scroll)
    }

    private func scroll(_ direction: MoveCommandDirection) {
        switch direction {
        case .down:
            scrollOffset = min(scrollOffset + scrollStep, maxScrollOffset)
        case .up:
            scrollOffset = max(scrollOffset - scrollStep, 0)
        default:
            return
        }
        withAnimation(Motion.crossfade) {
            scrollPosition.scrollTo(y: scrollOffset)
        }
    }
}
