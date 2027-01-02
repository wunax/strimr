import SwiftUI

#if !os(tvOS)
    /// One review in full. Spoilers show right away: opening the review was the choice to read them.
    struct ReviewDetailView: View {
        @Environment(\.dismiss) private var dismiss

        let review: MediaReview

        var body: some View {
            NavigationStack {
                ScrollView {
                    ReviewContent(review: review)
                        .padding(20)
                }
                .navigationTitle("reviews.detail.title")
                #if os(iOS)
                    .navigationBarTitleDisplayMode(.inline)
                #endif
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button("common.actions.close") { dismiss() }
                        }
                    }
            }
            #if os(macOS)
            .frame(minWidth: 480, idealWidth: 560, minHeight: 420, idealHeight: 480)
            #else
            .presentationDetents([.medium, .large])
            .presentationSizing(.form)
            #endif
        }
    }
#endif
