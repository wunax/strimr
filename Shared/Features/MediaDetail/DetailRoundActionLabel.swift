import SwiftUI

/// 48 pt round icon with a short caption; filled icon and full-white caption when the state is on.
struct DetailRoundActionLabel: View {
    @Environment(\.isEnabled) private var isEnabled
    let title: LocalizedStringKey
    let systemImage: String
    let isActive: Bool
    let isLoading: Bool
    var ring: DownloadProgressRing.Value?

    var body: some View {
        VStack(spacing: 6) {
            ZStack {
                Circle()
                    .fill(.surfaceRaised)
                if let ring {
                    DownloadProgressRing(value: ring, lineWidth: 3)
                } else if isLoading {
                    ProgressView()
                } else {
                    Image(systemName: systemImage)
                        .font(.title3.weight(.semibold))
                        .foregroundStyle(isActive ? .textPrimary : .textSecondary)
                }
            }
            .frame(width: 48, height: 48)

            // A caption shrunk to fit keeps the baseline of the full-size ones beside it.
            ZStack(alignment: Alignment(horizontal: .center, vertical: .lastTextBaseline)) {
                Text(verbatim: "Hg")
                    .hidden()
                Text(title)
                    .foregroundStyle(isActive ? .textPrimary : .textSecondary)
            }
            .font(.cardMetadata)
            .lineLimit(1)
        }
        .frame(minWidth: 56)
        // A running download disables the button but its progress stays readable.
        .opacity(isEnabled || ring != nil ? 1 : 0.5)
        .contentShape(Rectangle())
    }
}
