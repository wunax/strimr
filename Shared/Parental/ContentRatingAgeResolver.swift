import Foundation

/// Turns a content rating (`PG-13`, `TV-14`, `fr/-12`, `FSK 16`…) into the minimum age it stands for.
struct ContentRatingAgeResolver: Sendable {
    enum Resolution: Equatable, Sendable {
        case age(Int)
        /// No rating, or a value that says the title is not rated.
        case unrated
        /// A rating neither the server nor the built-in table knows.
        case unknown
    }

    /// Ratings the server knows with their value, as the server spells them. Jellyfin provides them; when the values
    /// are ages they win over the built-in table, so the app agrees with the server's own filters.
    let serverRatings: [String: Int]
    private let serverTable: [String: Int]

    init(serverRatings: [String: Int] = [:]) {
        self.serverRatings = serverRatings
        let table = Dictionary(
            serverRatings.map { (Self.normalize($0.key), $0.value) },
            uniquingKeysWith: { first, _ in first },
        )
        serverTable = Self.holdsAges(table) ? table : [:]
    }

    /// Jellyfin before 10.10 rates on a 1 to 10 scale (R and TV-MA are 9), which cannot be compared with an age.
    private static func holdsAges(_ table: [String: Int]) -> Bool {
        !table.contains { key, value in
            guard let age = builtInAge(key), age >= 16 else { return false }
            return value <= 10
        }
    }

    func resolve(_ rating: String?) -> Resolution {
        guard let rating else { return .unrated }
        let key = Self.normalize(rating)
        if key.isEmpty || Self.unratedValues.contains(key) {
            return .unrated
        }
        if let age = serverTable[key] {
            return .age(age)
        }
        if let age = Self.builtInAge(key) {
            return .age(age)
        }
        return .unknown
    }

    /// Upper case, without the country prefix Plex adds (`fr/12`) or spaces.
    static func normalize(_ rating: String) -> String {
        var value = rating.trimmingCharacters(in: .whitespacesAndNewlines)
        if let slash = value.lastIndex(of: "/") {
            value = String(value[value.index(after: slash)...])
        }
        return value.uppercased().filter { !$0.isWhitespace }
    }

    private static let unratedValues: Set<String> = [
        "NR", "NOTRATED", "UNRATED", "NONE", "N/A", "NA", "UNKNOWN", "?",
    ]

    private static let table: [String: Int] = [
        // United States: MPAA, then the TV Parental Guidelines.
        "G": 0, "APPROVED": 0, "PASSED": 0, "PG": 10, "PG-13": 13, "R": 17, "NC-17": 18, "X": 18,
        "TV-Y": 0, "TV-Y7": 7, "TV-Y7-FV": 7, "TV-G": 0, "TV-PG": 10, "TV-14": 14, "TV-MA": 17,
        // France (CSA, cinema visas).
        "TP": 0, "TOUSPUBLICS": 0, "U": 0,
        // United Kingdom (BBFC).
        "UC": 0, "12A": 12, "R18": 18,
        // Australia and Canada.
        "M": 15, "MA15+": 15, "R18+": 18, "X18+": 18, "14A": 14, "18A": 18, "E": 0,
        // Netherlands (Kijkwijzer) and Germany (FSK) spell "all ages" these ways.
        "AL": 0, "FSK0": 0, "FSK-0": 0, "ALL": 0,
    ]

    private static func builtInAge(_ key: String) -> Int? {
        if let age = table[key] {
            return age
        }
        // TV ratings carry content descriptors: `TV-PG-LV`, `TV-14-D`.
        if key.hasPrefix("TV-"), let dash = key.dropFirst(3).firstIndex(of: "-") {
            let base = String(key[..<dash])
            if let age = table[base] {
                return age
            }
        }
        return numericAge(key)
    }

    /// `12`, `-12`, `+12`, `12+`, `FSK16`, `FSK-16`, `M18`, `PEGI12`, `DE-16`…
    private static func numericAge(_ key: String) -> Int? {
        let digits = key.drop { !$0.isNumber }
        let number = digits.prefix { $0.isNumber }
        guard !number.isEmpty, number.count <= 2, let age = Int(number) else { return nil }
        let prefix = key[..<digits.startIndex].filter { $0 != "-" && $0 != "+" }
        let suffix = digits.dropFirst(number.count).filter { $0 != "+" }
        guard suffix.isEmpty, prefix.isEmpty || knownAgePrefixes.contains(String(prefix)) else { return nil }
        return age
    }

    private static let knownAgePrefixes: Set<String> = ["FSK", "M", "PEGI", "DE", "FR", "K", "AL", "R", "MA", "A"]
}
