import SwiftUI

extension View {
    /// Keeps a setting's explanation with its row, so one-row sections are not needed just to carry a footer.
    func settingsDescription(_ description: LocalizedStringKey) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            self
            Text(description)
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
    }
}
