import SwiftUI

/// Text content limited to `lineLimit` lines that, when enabled, drops lines down to none if the height it is given
/// cannot hold them all.
struct HeightFittingLines<Content: View>: View {
    let lineLimit: Int
    var isEnabled = true
    @ViewBuilder let content: (Int) -> Content

    var body: some View {
        if isEnabled {
            ViewThatFits(in: .vertical) {
                ForEach((1 ... lineLimit).reversed(), id: \.self) { lines in
                    content(lines)
                }
                Color.clear.frame(height: 0)
            }
        } else {
            content(lineLimit)
        }
    }
}
