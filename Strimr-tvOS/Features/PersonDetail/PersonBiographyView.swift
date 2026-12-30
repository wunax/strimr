import SwiftUI

/// The whole biography of a person, opened from the cut-off one on their page.
struct PersonBiographyView: View {
    let name: String
    let facts: String
    let biography: String

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 32) {
            VStack(alignment: .leading, spacing: 12) {
                Text(name)
                    .font(.heroTitle)
                    .foregroundStyle(.textPrimary)
                if !facts.isEmpty {
                    Text(facts)
                        .font(.facts)
                        .foregroundStyle(.textSecondary)
                }
            }
            ReadingText(text: biography)
        }
        .frame(maxWidth: 1200, maxHeight: .infinity, alignment: .leading)
        .padding(.vertical, 80)
        .frame(maxWidth: .infinity)
        .onExitCommand { dismiss() }
    }
}
