import SwiftUI

#if !os(tvOS)
    /// Author, rating and the whole text.
    struct ReviewContent: View {
        let review: MediaReview

        var body: some View {
            VStack(alignment: .leading, spacing: 20) {
                ReviewDetailHeader(review: review)

                Text(verbatim: review.message)
                    .font(.bodyText)
                    .foregroundStyle(.textPrimary.opacity(0.9))
                    .lineSpacing(4)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)

                if let link = review.webLink {
                    Link(destination: link) {
                        Label("reviews.detail.readFull", systemImage: "arrow.up.right")
                            .padding(.vertical, 8)
                    }
                    .actionButtonStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
#endif

/// Avatar, name, date or publication, and the rating of an opened review.
struct ReviewDetailHeader: View {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @ScaledMetric(relativeTo: .headline) private var avatarSize = ReviewMetrics.detailAvatarSize

    let review: MediaReview

    var body: some View {
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 12))
            : AnyLayout(HStackLayout(spacing: 12))
        layout {
            HStack(spacing: ReviewMetrics.avatarSpacing) {
                ReviewAvatar(author: review.author, size: min(avatarSize, ReviewMetrics.maxAvatarSize))
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: review.author.name)
                        .font(.rowTitle)
                        .foregroundStyle(.textPrimary)
                    if let subtitle = review.subtitle() {
                        Text(verbatim: subtitle)
                            .font(.facts)
                            .foregroundStyle(.textSecondary)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .accessibilityElement(children: .combine)

            ReviewRatingView(review: review)
                .font(.facts)
                .layoutPriority(1)
        }
    }
}
