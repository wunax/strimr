#if !os(tvOS)
    import SwiftUI

    /// A text cut after a few lines, with a button to read the rest. A text that fits has no button.
    struct ExpandableText: View {
        let text: String
        let lineLimit: Int

        @State private var isExpanded = false
        @State private var collapsedHeight: CGFloat = 0
        @State private var fullHeight: CGFloat = 0

        var body: some View {
            VStack(alignment: .leading, spacing: 8) {
                Text(text)
                    .font(.body)
                    .foregroundStyle(.textSecondary)
                    .multilineTextAlignment(.leading)
                    .lineLimit(isExpanded ? nil : lineLimit)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(alignment: .topLeading) {
                        measuredText(lineLimit: lineLimit)
                            .onGeometryChange(for: CGFloat.self, of: \.size.height) { collapsedHeight = $0 }
                        measuredText(lineLimit: nil)
                            .onGeometryChange(for: CGFloat.self, of: \.size.height) { fullHeight = $0 }
                    }

                if fullHeight > collapsedHeight + 1 {
                    Button {
                        isExpanded.toggle()
                    } label: {
                        Text(isExpanded ? "common.actions.showLess" : "common.actions.readMore")
                            .font(.facts)
                            .fontWeight(.semibold)
                            .foregroundStyle(.textPrimary)
                    }
                    #if os(macOS)
                    .buttonStyle(.plain)
                    #endif
                }
            }
        }

        private func measuredText(lineLimit: Int?) -> some View {
            Text(text)
                .font(.body)
                .lineLimit(lineLimit)
                .fixedSize(horizontal: false, vertical: true)
                .hidden()
        }
    }
#endif
