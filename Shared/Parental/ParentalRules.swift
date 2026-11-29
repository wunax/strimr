import Foundation

/// What the server tells about a movie or series: its library and rating. Episodes and seasons are judged with the
/// record of their series.
struct ParentalRecord: Hashable, Sendable {
    let libraryID: String?
    let rating: String?
    /// Plex's own age for the title, used when the rating itself is unknown.
    let ratingAge: Int?
}

enum ParentalVerdict: Equatable, Sendable {
    case allowed
    case blocked(Reason)

    enum Reason: Equatable, Sendable {
        case library
        case rating
        case unrated
    }

    var isAllowed: Bool {
        self == .allowed
    }
}

/// The facts a verdict needs about one item.
struct ParentalSubject: Equatable, Sendable {
    enum Root: Equatable, Sendable {
        /// Movies and series are their own root.
        case itself
        case resolved(ParentalRecord)
        /// The series could not be loaded: the item is treated as unrated.
        case unavailable
    }

    var server: ServerIdentity
    /// From the item or from the list it comes from; nil when only the root record knows it.
    var libraryID: String?
    var rating: String?
    var ratingAge: Int?
    var root: Root
}

enum ParentalRules {
    static func verdict(
        for subject: ParentalSubject,
        controls: ParentalControls,
        resolver: ContentRatingAgeResolver,
    ) -> ParentalVerdict {
        if case let .only(allowed) = controls.libraries {
            let libraryID = subject.libraryID ?? subject.rootRecord?.libraryID
            guard let libraryID, allowed.contains(LibraryIdentity(server: subject.server, libraryID: libraryID)) else {
                return .blocked(.library)
            }
        }
        guard let maxAge = controls.maxAge else { return .allowed }
        // The series may be stricter than the item, but an item already over the limit stays blocked.
        if subject.root == .unavailable,
           let age = age(rating: subject.rating, fallback: subject.ratingAge, resolver: resolver), age > maxAge
        {
            return .blocked(.rating)
        }
        guard let age = effectiveAge(of: subject, resolver: resolver) else {
            return controls.allowsUnrated ? .allowed : .blocked(.unrated)
        }
        return age <= maxAge ? .allowed : .blocked(.rating)
    }

    /// The strictest age known between the item and its series; nil when neither is rated.
    static func effectiveAge(of subject: ParentalSubject, resolver: ContentRatingAgeResolver) -> Int? {
        if subject.root == .unavailable {
            return nil
        }
        var ages: [Int] = []
        if let age = age(rating: subject.rating, fallback: subject.ratingAge, resolver: resolver) {
            ages.append(age)
        }
        if let record = subject.rootRecord,
           let age = age(rating: record.rating, fallback: record.ratingAge, resolver: resolver)
        {
            ages.append(age)
        }
        return ages.max()
    }

    private static func age(rating: String?, fallback: Int?, resolver: ContentRatingAgeResolver) -> Int? {
        switch resolver.resolve(rating) {
        case let .age(age):
            age
        case .unknown:
            fallback
        case .unrated:
            rating == nil ? fallback : nil
        }
    }
}

extension ParentalSubject {
    var rootRecord: ParentalRecord? {
        guard case let .resolved(record) = root else { return nil }
        return record
    }
}

extension MediaItem {
    /// The movie or series whose record judges this item; nil for an item that is its own root.
    var parentalRootID: String? {
        switch type {
        case .episode:
            grandparentRatingKey ?? parentRatingKey
        case .season:
            grandparentRatingKey ?? parentRatingKey
        case .movie, .series, .clip, .collection, .playlist, .folder, .unknown:
            nil
        }
    }

    /// Collections, playlists and folders only hold other items, which are judged one by one.
    var isParentalContainer: Bool {
        type == .collection || type == .playlist || type == .folder
    }
}
