import Foundation

/// Restrictions of a child profile. Content must pass both the library and the age filters.
struct ParentalControls: Codable, Hashable, Sendable {
    enum LibraryScope: Codable, Hashable, Sendable {
        case all
        /// Libraries added later to a server are excluded.
        case only(Set<LibraryIdentity>)
    }

    static let ageOptions = [3, 7, 10, 12, 13, 16]

    var libraries: LibraryScope
    /// nil: no age limit.
    var maxAge: Int?
    var allowsUnrated: Bool
    var allowsLiveTV: Bool

    init(libraries: LibraryScope = .all, maxAge: Int? = 10, allowsUnrated: Bool = false, allowsLiveTV: Bool = false) {
        self.libraries = libraries
        self.maxAge = maxAge
        self.allowsUnrated = allowsUnrated
        self.allowsLiveTV = allowsLiveTV
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        libraries = try container.decodeIfPresent(LibraryScope.self, forKey: .libraries) ?? .all
        maxAge = try container.decodeIfPresent(Int.self, forKey: .maxAge)
        allowsUnrated = try container.decodeIfPresent(Bool.self, forKey: .allowsUnrated) ?? false
        allowsLiveTV = try container.decodeIfPresent(Bool.self, forKey: .allowsLiveTV) ?? false
    }

    /// All libraries without an age limit lets everything through, which the editor refuses.
    var restrictsContent: Bool {
        maxAge != nil || libraries != .all
    }

    func allows(_ library: LibraryIdentity) -> Bool {
        switch libraries {
        case .all:
            true
        case let .only(allowed):
            allowed.contains(library)
        }
    }

    /// Libraries of `server` the profile may open, nil when every library is allowed.
    func allowedLibraryIDs(on server: ServerIdentity) -> Set<String>? {
        guard case let .only(allowed) = libraries else { return nil }
        return Set(allowed.filter { $0.server == server }.map(\.libraryID))
    }
}

enum ParentalError: LocalizedError, Equatable {
    case blocked

    var errorDescription: String? {
        String(localized: "parental.blocked.message")
    }
}

extension Error {
    var isParentalBlock: Bool {
        (self as? ParentalError) == .blocked
    }
}
