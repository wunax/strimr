import Foundation

/// The user's own rating of a title, out of five stars with half stars.
nonisolated struct UserRating: Hashable, Codable, Sendable {
    static let range = 1 ... 10

    /// One unit per half star.
    let value: Int

    init?(value: Int) {
        guard Self.range.contains(value) else { return nil }
        self.value = value
    }

    /// Nil when the server reports no rating.
    init?(serverValue: Double?) {
        guard let serverValue, serverValue.isFinite, serverValue > 0 else { return nil }
        // Bounded before the conversion, which traps on a value out of `Int`'s range.
        let bounded = min(max(serverValue.rounded(), Double(Self.range.lowerBound)), Double(Self.range.upperBound))
        value = Int(bounded)
    }

    var stars: Double {
        Double(value) / 2
    }

    var serverValue: Double {
        Double(value)
    }

    /// "4.5", or "4" for a whole number of stars.
    var formattedStars: String {
        stars.formatted(.number.precision(.fractionLength(0 ... 1)))
    }
}
