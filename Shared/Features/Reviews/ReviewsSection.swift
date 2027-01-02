import SwiftUI

extension MediaDetailViewModel {
    /// The title the page's reviews are about: the series, on every page of it. Nil until the series is known.
    var reviewedMedia: MediaItem? {
        switch media.type {
        case .season, .episode: parentSeries?.mediaItem
        case .movie, .show, .clip: media.mediaItem
        }
    }
}

extension View {
    /// Loads the reviews of `media`, and lets go of those of the title shown before. Belongs on the page itself: the
    /// section stays out of the layout until there is something to show.
    func loadsReviews(of media: MediaItem?, into reviews: Binding<MediaReviewsViewModel?>) -> some View {
        modifier(ReviewsLoader(media: media, reviews: reviews))
    }
}

private struct ReviewsLoader: ViewModifier {
    @Environment(MediaServices.self) private var services
    @Environment(SessionManager.self) private var sessionManager

    let media: MediaItem?
    @Binding var reviews: MediaReviewsViewModel?

    @State private var loadedKey: Key?

    /// Everything the reviews depend on: the title and its match, and who reads them.
    private struct Key: Hashable {
        let media: MediaIdentity?
        let guid: String?
        let service: ObjectIdentifier
        let isChildProfile: Bool
    }

    private var key: Key {
        Key(
            media: media?.identity,
            guid: media?.plexGuidID,
            service: ObjectIdentifier(services.reviews),
            isChildProfile: sessionManager.isChildProfileActive,
        )
    }

    func body(content: Content) -> some View {
        content.task(id: key) {
            let key = key
            // The page only came back.
            guard key != loadedKey else { return }
            loadedKey = nil
            reviews = nil
            guard let media, !key.isChildProfile else { return }
            // Handed over once both kinds of reviews are there, so the section comes in complete.
            let loaded = MediaReviewsViewModel(media: media, service: services.reviews)
            await loaded.loadIfNeeded()
            guard !Task.isCancelled, loaded.hasReviews else { return }
            loadedKey = key
            reviews = loaded
        }
    }
}

/// The "Ratings & Reviews" row of a detail page. Shows nothing at all without reviews of `media`.
struct ReviewsSection: View {
    @Environment(SessionManager.self) private var sessionManager
    let reviews: MediaReviewsViewModel?
    let media: MediaItem?

    var body: some View {
        // The page can already show another title or belong to a child while the last reviews are still around.
        if let reviews, reviews.hasReviews, reviews.media.identity == media?.identity,
           !sessionManager.isChildProfileActive
        {
            ReviewsSectionContent(viewModel: reviews)
                .id(reviews.media.identity)
        }
    }
}

struct ReviewsSectionContent: View {
    let viewModel: MediaReviewsViewModel
    @State private var selectedReview: MediaReview?
    #if !os(tvOS)
        @State private var isShowingAll = false
    #endif

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Divider()

            #if os(tvOS)
                HStack(spacing: 28) {
                    Text("reviews.title")
                        .font(.sectionTitle)
                        .foregroundStyle(.textPrimary)
                    ReviewSourcePicker(viewModel: viewModel)
                }
                // Full width, so moving up from a card on the right still reaches the chips.
                .frame(maxWidth: .infinity, alignment: .leading)
                .focusSection()
                rail
            #else
                MediaHubSection(title: String(localized: "reviews.title"), onViewAll: { isShowingAll = true }) {
                    ReviewSourcePicker(viewModel: viewModel)
                    rail
                }
            #endif
        }
        .padding(.horizontal, LayoutMetrics.detailSectionMargin)
        .environment(\.railPageMargin, LayoutMetrics.detailSectionMargin)
        .padding(.bottom, 32)
        .reviewDetailPresentation($selectedReview)
        #if !os(tvOS)
            .sheet(isPresented: $isShowingAll) {
                ReviewsListView(viewModel: viewModel)
            }
        #endif
    }

    private var rail: some View {
        ReviewsRail(viewModel: viewModel) { selectedReview = $0 }
            // Starts at its first card again after switching between users and critics.
            .id(viewModel.source)
    }
}

extension View {
    /// Opens a review: a sheet, or a full screen on tvOS that returns to the card it came from.
    func reviewDetailPresentation(_ review: Binding<MediaReview?>) -> some View {
        taskPresentation(item: review, style: .fullScreen) { review in
            ReviewDetailView(review: review)
        }
    }
}

/// Ends a list of reviews: asks for the next page when it comes on screen, and offers another try when that fails.
/// Only once per appearance, since a lazy stack keeps it alive off screen, where it would load page after page.
struct ReviewsFooter: View {
    let viewModel: MediaReviewsViewModel

    var body: some View {
        if viewModel.hasMore {
            ProgressView()
                .onAppear { loadMore() }
        } else if viewModel.source == .community, viewModel.failedToLoadMore {
            Button("common.actions.retry") { loadMore() }
                .actionButtonStyle(.secondary)
                .controlSize(.small)
        }
    }

    private func loadMore() {
        // Not tied to the view, which can scroll away while the page loads.
        Task { await viewModel.loadMore() }
    }
}

/// "Plex Users" and "Critics", when there are reviews of both.
struct ReviewSourcePicker: View {
    let viewModel: MediaReviewsViewModel

    var body: some View {
        if viewModel.sources.count > 1 {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: LayoutMetrics.chipSpacing) { chips }
                VStack(alignment: .leading, spacing: LayoutMetrics.chipSpacing) { chips }
            }
        }
    }

    private var chips: some View {
        ForEach(viewModel.sources, id: \.self) { source in
            FilterChip(title: String(localized: source.title), isSelected: viewModel.source == source) {
                viewModel.source = source
            }
        }
    }
}

private struct ReviewsRail: View {
    @Environment(\.railPageMargin) private var pageMargin
    #if os(macOS)
        private let sizeClass: UserInterfaceSizeClass? = nil
    #else
        @Environment(\.horizontalSizeClass) private var sizeClass
    #endif
    /// Grows the cards with the text, until one fills the screen.
    @ScaledMetric(relativeTo: .subheadline) private var textScale: CGFloat = 1

    let viewModel: MediaReviewsViewModel
    let onSelect: (MediaReview) -> Void

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            LazyHStack(alignment: .top, spacing: LayoutMetrics.railSpacing(for: .portrait)) {
                ForEach(viewModel.reviews) { review in
                    Button { onSelect(review) } label: {
                        ReviewCard(review: review)
                    }
                    .buttonStyle(.cardLift)
                    .containerRelativeFrame(.horizontal) { width, _ in
                        min(ReviewMetrics.cardWidth(sizeClass: sizeClass) * max(textScale, 1), width - 2 * pageMargin)
                    }
                    .onAppear {
                        // Not tied to the card, which can scroll away while the page loads.
                        Task { await viewModel.loadMoreIfNeeded(current: review) }
                    }
                }

                ReviewsFooter(viewModel: viewModel)
                    .padding(ReviewMetrics.cardPadding)
                    .frame(maxHeight: .infinity)
            }
            .padding(.vertical, LayoutMetrics.railVerticalInset)
        }
        #if !os(tvOS)
        .padding(.vertical, -LayoutMetrics.railVerticalInset)
        #endif
        .railBleed(pageMargin: pageMargin)
        .mouseDragScrolling()
        #if os(tvOS)
            .scrollClipDisabled()
            .focusSection()
        #endif
    }
}
