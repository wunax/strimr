import SwiftUI

extension MediaReview {
    /// "2 days ago" for a user, the publication for a critic.
    func subtitle(now: Date = .now) -> String? {
        switch source {
        case .community: date.map { ReviewDateFormat.string(for: $0, now: now) }
        case .critic: publication ?? date.map { ReviewDateFormat.string(for: $0, now: now) }
        }
    }

    /// The text without its blank lines, so a card shows as much of it as possible.
    var excerpt: String {
        message
            .split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
            .joined(separator: "\n")
    }

    /// Only web pages: the address comes from the provider and is handed to the browser.
    var webLink: URL? {
        guard let link, ["https", "http"].contains(link.scheme?.lowercased()) else { return nil }
        return link
    }

    /// Everything a card shows, read as one element. The text of a review with spoilers stays out.
    func cardAccessibilityLabel(now: Date = .now) -> String {
        [
            author.name,
            subtitle(now: now),
            rating.map { UserRating.accessibilityValue($0.value) },
            verdict.map { String(localized: $0.title) },
            hasSpoilers ? String(localized: "reviews.spoilers.title") : message,
        ]
        .compactMap(\.self)
        .joined(separator: ", ")
    }
}

extension MediaReview.Source {
    var title: LocalizedStringResource {
        switch self {
        case .community: "reviews.source.community"
        case .critic: "reviews.source.critics"
        }
    }
}

extension MediaReview.Verdict {
    var title: LocalizedStringResource {
        switch self {
        case .fresh: "reviews.verdict.fresh"
        case .rotten: "reviews.verdict.rotten"
        }
    }

    var systemImage: String {
        switch self {
        case .fresh: "hand.thumbsup.fill"
        case .rotten: "hand.thumbsdown.fill"
        }
    }
}

enum ReviewDateFormat {
    private static let relativeInterval: TimeInterval = 7 * 24 * 60 * 60
    /// The last minute, and up to an hour ahead: this device's clock can be slow.
    private static let nowRange: Range<TimeInterval> = -60 * 60 ..< 60

    /// Relative during the first week, the date after it.
    static func string(for date: Date, now: Date = .now) -> String {
        guard abs(now.timeIntervalSince(date)) < relativeInterval else {
            return date.formatted(date: .abbreviated, time: .omitted)
        }
        let isNow = nowRange.contains(now.timeIntervalSince(date))
        let formatter = RelativeDateTimeFormatter()
        formatter.unitsStyle = .full
        formatter.dateTimeStyle = .named
        formatter.formattingContext = .beginningOfSentence
        return formatter.localizedString(for: isNow ? now : date, relativeTo: now)
    }
}
