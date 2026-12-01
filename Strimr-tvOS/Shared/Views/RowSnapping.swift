import SwiftUI

/// Focus scrolling for a vertical stack of rows that moves one row per press and lands on the top of the row, title
/// included. The focus engine alone scrolls just enough to show the focused card, which cuts the title off when moving
/// up, and moving along a row it nudges the scroll to make room for the card's lift.
///
/// Keep one in `@State`, mark each row with `.snappingRow(_:in:)`, the stack holding them with
/// `.rowSnappingContent()`, and the scroll view with `.snapsToRows(_:)`.
@MainActor
final class RowSnapping {
    fileprivate nonisolated static let contentSpace = "RowSnapping.content"

    fileprivate var rowTops: [AnyHashable: CGFloat] = [:]
    fileprivate var offset: CGFloat = 0

    /// The focus engine scrolls to show the focused card past the edge it moves towards, so that card sits at that edge
    /// of the proposed area: the row to show is the one whose matching edge lies closest. A small scroll that only
    /// makes room for the card's lift lands back on the row already at the top. That row is the one nearest the
    /// current offset rather than one past it, since a move can come while the scroll is still settling.
    fileprivate func target(toward proposed: CGFloat, viewportHeight: CGFloat) -> CGFloat? {
        let tops = rowTops.values.sorted()
        guard let current = tops.indices.min(by: { abs(tops[$0] - offset) < abs(tops[$1] - offset) }) else {
            return nil
        }
        // Layout passes propose the offset already in place. Rows short enough to share the screen, such as the
        // Explore actions, would otherwise hand the place to the row below them.
        if abs(proposed - offset) < 1, abs(tops[current] - offset) < 1 {
            return tops[current]
        }
        if proposed >= offset {
            let proposedBottom = proposed + viewportHeight
            let index = tops.indices[current...].min { lhs, rhs in
                abs(bottom(of: lhs, in: tops, viewportHeight: viewportHeight) - proposedBottom)
                    < abs(bottom(of: rhs, in: tops, viewportHeight: viewportHeight) - proposedBottom)
            }
            return index.map { tops[$0] }
        }
        return tops[...current].min { abs($0 - proposed) < abs($1 - proposed) }
    }

    /// Rows are only measured by their tops, so a row ends where the next one starts.
    private func bottom(of index: Int, in tops: [CGFloat], viewportHeight: CGFloat) -> CGFloat {
        tops.indices.contains(index + 1) ? tops[index + 1] : tops[index] + viewportHeight
    }
}

private struct RowSnappingBehavior: ScrollTargetBehavior {
    let snapping: RowSnapping

    func updateTarget(_ target: inout ScrollTarget, context: TargetContext) {
        MainActor.assumeIsolated {
            let proposed = target.rect.minY
            if let top = snapping.target(toward: proposed, viewportHeight: context.containerSize.height) {
                target.rect.origin.y = top
            }
        }
    }
}

extension View {
    func snapsToRows(_ snapping: RowSnapping) -> some View {
        scrollTargetBehavior(RowSnappingBehavior(snapping: snapping))
            .onScrollGeometryChange(for: CGFloat.self) { geometry in
                geometry.contentOffset.y + geometry.contentInsets.top
            } action: { _, offset in
                snapping.offset = offset
            }
    }

    func rowSnappingContent() -> some View {
        coordinateSpace(.named(RowSnapping.contentSpace))
    }

    func snappingRow(_ id: some Hashable, in snapping: RowSnapping) -> some View {
        modifier(SnappingRow(id: AnyHashable(id), snapping: snapping))
    }
}

private struct SnappingRow: ViewModifier {
    let id: AnyHashable
    let snapping: RowSnapping

    @State private var top: CGFloat?

    func body(content: Content) -> some View {
        content
            .onGeometryChange(for: CGFloat.self) { $0.frame(in: .named(RowSnapping.contentSpace)).minY } action: {
                top = $0
                snapping.rowTops[id] = $0
            }
            // Geometry is only reported when it changes, so a row coming back unmoved, after a pushed page or another
            // tab, registers again from here.
            .onAppear { snapping.rowTops[id] = top }
            .onDisappear { snapping.rowTops[id] = nil }
    }
}
