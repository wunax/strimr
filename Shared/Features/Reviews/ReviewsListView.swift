import SwiftUI

#if !os(tvOS)
    /// All reviews of a title, opened from the header of their section.
    struct ReviewsListView: View {
        @Environment(\.dismiss) private var dismiss
        @State private var selectedReview: MediaReview?
        #if os(iOS)
            @Environment(\.horizontalSizeClass) private var sizeClass
        #endif
        @ScaledMetric(relativeTo: .subheadline) private var minCardWidth: CGFloat = 300

        let viewModel: MediaReviewsViewModel

        private let spacing: CGFloat = 12

        var body: some View {
            NavigationStack {
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        ReviewSourcePicker(viewModel: viewModel)

                        LazyVGrid(columns: columns, spacing: spacing) {
                            ForEach(viewModel.reviews) { review in
                                Button { selectedReview = review } label: {
                                    ReviewCard(review: review, reservesLines: !isSingleColumn)
                                }
                                .buttonStyle(.cardLift)
                                .onAppear {
                                    Task { await viewModel.loadMoreIfNeeded(current: review) }
                                }
                            }
                        }

                        // Lazy, so it only asks for more once it comes near the screen.
                        LazyVStack {
                            ReviewsFooter(viewModel: viewModel)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(LayoutMetrics.detailSectionMargin)
                }
                .navigationTitle("reviews.title")
                #if os(iOS)
                    .navigationBarTitleDisplayMode(.inline)
                #endif
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button("common.actions.close") { dismiss() }
                        }
                    }
                    .reviewDetailPresentation($selectedReview)
            }
            #if os(macOS)
            .frame(minWidth: 520, idealWidth: 860, minHeight: 480, idealHeight: 680)
            #else
            .presentationSizing(.page)
            #endif
        }

        private var isSingleColumn: Bool {
            #if os(iOS)
                sizeClass == .compact
            #else
                false
            #endif
        }

        /// As many columns as fit; one that is always there, since a large text size can need more than the width.
        private var columns: [GridItem] {
            [GridItem(.adaptive(minimum: min(minCardWidth, 340)), spacing: spacing, alignment: .top)]
        }
    }
#endif
