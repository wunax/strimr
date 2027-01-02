import SwiftUI

/// One review of the rail or the list.
struct ReviewCard: View {
    let review: MediaReview
    /// Keeps the room of all lines under a short text, so cards beside each other are equally tall.
    var reservesLines = true

    var body: some View {
        VStack(alignment: .leading, spacing: ReviewMetrics.cardSpacing) {
            ReviewCardHeader(review: review)

            if review.hasSpoilers {
                ReviewSpoilerNotice(lines: reservesLines ? 5 : 3)
            } else {
                Text(verbatim: review.excerpt)
                    .reviewExcerptStyle(lines: 5, reservesSpace: reservesLines)
            }
        }
        .padding(ReviewMetrics.cardPadding)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(ReviewCardSurface())
        .contentShape(RoundedRectangle(cornerRadius: LayoutMetrics.tileCornerRadius, style: .continuous))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: review.cardAccessibilityLabel()))
    }
}

private struct ReviewCardSurface: View {
    #if os(tvOS)
        @Environment(\.isFocused) private var isFocused
    #else
        private let isFocused = false
    #endif

    var body: some View {
        RoundedRectangle(cornerRadius: LayoutMetrics.tileCornerRadius, style: .continuous)
            .fill(isFocused ? Color.white.opacity(0.26) : .surfaceSubtle)
            .animation(Motion.focus, value: isFocused)
    }
}

private struct ReviewCardHeader: View {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @ScaledMetric(relativeTo: .subheadline) private var avatarSize = ReviewMetrics.cardAvatarSize

    let review: MediaReview

    var body: some View {
        if dynamicTypeSize.isAccessibilitySize {
            VStack(alignment: .leading, spacing: ReviewMetrics.cardSpacing) {
                author(lines: 2)
                // Cards without a rating keep its line, or they would be shorter than their neighbours.
                Text(verbatim: " ")
                    .frame(maxWidth: .infinity)
                    .overlay(alignment: .leading) { ReviewRatingView(review: review) }
                    .font(.cardMetadata)
            }
        } else {
            HStack(spacing: 8) {
                author(lines: 1)
                ReviewRatingView(review: review)
                    .font(.cardMetadata)
                    .layoutPriority(1)
            }
        }
    }

    private func author(lines: Int) -> some View {
        HStack(spacing: ReviewMetrics.avatarSpacing) {
            ReviewAvatar(author: review.author, size: min(avatarSize, ReviewMetrics.maxAvatarSize))
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: review.author.name)
                    .font(.cardTitle)
                    .foregroundStyle(.textPrimary)
                    .lineLimit(lines)
                Text(verbatim: review.subtitle() ?? " ")
                    .font(.cardMetadata)
                    .foregroundStyle(.textSecondary)
                    .lineLimit(lines)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

private struct ReviewSpoilerNotice: View {
    let lines: Int

    var body: some View {
        Text(verbatim: " ")
            .reviewExcerptStyle(lines: lines, reservesSpace: true)
            .overlay {
                VStack(spacing: 4) {
                    Text("reviews.spoilers.title")
                        .font(.cardTitle)
                        .foregroundStyle(.textPrimary)
                    Text("reviews.spoilers.hint")
                        .font(.cardMetadata)
                        .foregroundStyle(.textSecondary)
                }
                .multilineTextAlignment(.center)
            }
    }
}

private extension View {
    func reviewExcerptStyle(lines: Int, reservesSpace: Bool) -> some View {
        #if os(tvOS)
            font(.bodyText)
                .foregroundStyle(.textPrimary.opacity(0.85))
                .lineSpacing(4)
                .lineLimit(lines, reservesSpace: reservesSpace)
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .topLeading)
        #else
            font(.subheadline)
                .foregroundStyle(.textPrimary.opacity(0.85))
                .lineSpacing(2)
                .lineLimit(lines, reservesSpace: reservesSpace)
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .topLeading)
        #endif
    }
}

enum ReviewMetrics {
    static var cardPadding: CGFloat {
        #if os(tvOS)
            28
        #else
            16
        #endif
    }

    static var cardSpacing: CGFloat {
        #if os(tvOS)
            20
        #else
            12
        #endif
    }

    static var cardAvatarSize: CGFloat {
        #if os(tvOS)
            60
        #else
            36
        #endif
    }

    static var detailAvatarSize: CGFloat {
        #if os(tvOS)
            88
        #else
            48
        #endif
    }

    /// Avatars grow with the text, but not so far that the name beside them has no room.
    static var maxAvatarSize: CGFloat {
        #if os(tvOS)
            88
        #else
            64
        #endif
    }

    static var avatarSpacing: CGFloat {
        #if os(tvOS)
            18
        #else
            10
        #endif
    }

    /// Width of a card in the rail at the default text size.
    static func cardWidth(sizeClass: UserInterfaceSizeClass?) -> CGFloat {
        #if os(tvOS)
            540
        #elseif os(macOS)
            380
        #else
            sizeClass == .compact ? 306 : 380
        #endif
    }
}
