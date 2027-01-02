import SwiftUI

/// Avatar of a review's author: their picture over their initials, which show until it is there.
struct ReviewAvatar: View {
    let author: ReviewAuthor
    let size: CGFloat

    @Environment(\.displayScale) private var displayScale

    var body: some View {
        ProfileInitialsAvatar(initials: ProfileChoice.initials(for: author.name), tint: tint)
            .overlay {
                if let url = author.avatarURL, url.scheme?.lowercased() == "https" {
                    // Decoded at this size and kept in memory, so scrolling neither loads it again nor holds the
                    // original.
                    ArtworkResourceView(
                        resource: .url(url),
                        pixelSize: ArtworkPixelSize(
                            displaySize: CGSize(width: size, height: size),
                            scale: displayScale,
                        ),
                    )
                }
            }
            .frame(width: size, height: size)
            .clipShape(Circle())
            .accessibilityHidden(true)
    }

    /// Critics have no account and share a neutral tint.
    private var tint: Color {
        author.id.map { ProfileTint.color(for: $0) } ?? Color(white: 0.42)
    }
}

struct ReviewStarsView: View {
    let rating: UserRating

    var body: some View {
        HStack(spacing: 2) {
            ForEach(0 ..< RatingStarsLayout.starCount, id: \.self) { index in
                Image(systemName: RatingStarsLayout.fill(ofStar: index, value: rating.value).systemImage)
            }
        }
        .foregroundStyle(.textPrimary)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: UserRating.accessibilityValue(rating.value)))
    }
}

/// Whether a critic liked the title, told by the word and the thumb and not by the color alone.
struct ReviewVerdictLabel: View {
    let verdict: MediaReview.Verdict

    var body: some View {
        HStack(spacing: 5) {
            Image(systemName: verdict.systemImage)
                .foregroundStyle(tint)
                .accessibilityHidden(true)
            Text(verdict.title)
                .foregroundStyle(.textPrimary)
        }
        .fontWeight(.semibold)
        .lineLimit(1)
        .fixedSize()
    }

    private var tint: Color {
        switch verdict {
        case .fresh: Color(red: 0.4, green: 0.85, blue: 0.5)
        case .rotten: Color(red: 1, green: 0.55, blue: 0.45)
        }
    }
}

/// The stars of a user or the verdict of a critic.
struct ReviewRatingView: View {
    let review: MediaReview

    var body: some View {
        if let rating = review.rating {
            ReviewStarsView(rating: rating)
        } else if let verdict = review.verdict {
            ReviewVerdictLabel(verdict: verdict)
        }
    }
}
