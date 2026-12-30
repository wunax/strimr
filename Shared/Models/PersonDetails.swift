import Foundation

/// Who a person is, beyond the name and photo: everything is optional, since sources rarely know all of it.
nonisolated struct PersonDetails: Hashable, Codable, Sendable {
    var role: PersonRole?
    var biography: String?
    var birthDate: CalendarDay?
    var deathDate: CalendarDay?
    var birthPlace: String?
    var socialLinks: [PersonSocialLink]

    /// Nil when there is nothing to show.
    init?(
        role: PersonRole? = nil,
        biography: String? = nil,
        birthDate: CalendarDay? = nil,
        deathDate: CalendarDay? = nil,
        birthPlace: String? = nil,
        socialLinks: [PersonSocialLink] = [],
    ) {
        self.role = role
        self.biography = Self.text(biography)
        self.birthDate = birthDate
        self.deathDate = deathDate
        self.birthPlace = Self.text(birthPlace)
        self.socialLinks = socialLinks

        let isEmpty = role == nil && self.biography == nil && birthDate == nil && deathDate == nil
            && self.birthPlace == nil && socialLinks.isEmpty
        guard !isEmpty else { return nil }
    }

    /// The age today, or at death.
    func age(on today: CalendarDay) -> Int? {
        guard let age = birthDate?.fullYears(until: deathDate ?? today) else { return nil }
        // Old entries often lack the date of death.
        return deathDate == nil && age > 120 ? nil : age
    }

    private static func text(_ value: String?) -> String? {
        let trimmed = value?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return trimmed.isEmpty ? nil : trimmed
    }
}

nonisolated enum PersonRole: String, Hashable, Codable, Sendable {
    case actor
    case director
    case producer
    case writer

    var title: String {
        switch self {
        case .actor: String(localized: "person.detail.role.actor")
        case .director: String(localized: "person.detail.role.director")
        case .producer: String(localized: "person.detail.role.producer")
        case .writer: String(localized: "person.detail.role.writer")
        }
    }
}

nonisolated enum PersonSocialNetwork: String, CaseIterable, Hashable, Codable, Sendable {
    case instagram
    case twitter
    case facebook
    case tiktok
    case youtube

    /// Brand names, the same in every language.
    var title: String {
        switch self {
        case .instagram: "Instagram"
        case .twitter: "X"
        case .facebook: "Facebook"
        case .tiktok: "TikTok"
        case .youtube: "YouTube"
        }
    }

    fileprivate var hosts: [String] {
        switch self {
        case .instagram: ["instagram.com"]
        case .twitter: ["twitter.com", "x.com"]
        case .facebook: ["facebook.com"]
        case .tiktok: ["tiktok.com"]
        case .youtube: ["youtube.com"]
        }
    }

    fileprivate func profileURL(handle: String) -> URL? {
        switch self {
        case .instagram: URL(string: "https://www.instagram.com/\(handle)")
        case .twitter: URL(string: "https://x.com/\(handle)")
        case .facebook: URL(string: "https://www.facebook.com/\(handle)")
        case .tiktok: URL(string: "https://www.tiktok.com/@\(handle)")
        case .youtube: URL(string: "https://www.youtube.com/@\(handle)")
        }
    }
}

nonisolated struct PersonSocialLink: Hashable, Codable, Sendable, Identifiable {
    let network: PersonSocialNetwork
    let url: URL

    var id: URL {
        url
    }

    /// Only web addresses of a known network: the value comes from a remote service and is opened as is.
    init?(address: String) {
        guard let url = URL(string: address), ["http", "https"].contains(url.scheme?.lowercased()),
              let host = url.host()?.lowercased(),
              let network = PersonSocialNetwork.allCases.first(where: { network in
                  network.hosts.contains { host == $0 || host.hasSuffix(".\($0)") }
              })
        else { return nil }
        self.network = network
        self.url = url
    }

    init?(network: PersonSocialNetwork, handle: String) {
        let handle = handle.hasPrefix("@") ? String(handle.dropFirst()) : handle
        guard handle.wholeMatch(of: /[A-Za-z0-9._\-]+/) != nil, let url = network.profileURL(handle: handle) else {
            return nil
        }
        self.network = network
        self.url = url
    }
}
