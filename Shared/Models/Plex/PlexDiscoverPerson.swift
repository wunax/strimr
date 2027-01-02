import Foundation

/// `/library/people/{tagKey}` on Discover. A person it does not know is a success with no entry.
nonisolated struct PlexDiscoverPersonResponse: Decodable {
    let person: PlexDiscoverPerson?

    private enum CodingKeys: String, CodingKey {
        case mediaContainer = "MediaContainer"
    }

    private enum ContainerKeys: String, CodingKey {
        case metadata = "Metadata"
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
            .nestedContainer(keyedBy: ContainerKeys.self, forKey: .mediaContainer)
        // An unreadable entry fails: as an unknown person it would clear the details kept offline.
        person = try container.decodeIfPresent([PlexDiscoverPerson].self, forKey: .metadata)?.first
    }
}

/// The endpoint is undocumented, so a field that is missing or has another type never costs the others.
nonisolated struct PlexDiscoverPerson: Decodable {
    let summary: String?
    let bornAt: String?
    let diedAt: String?
    let birthPlace: String?
    /// The department the person is known for, such as `Acting`.
    let knownFor: String?
    /// Every department the person has credits in, the one with the most first.
    let creditTypes: [String]
    let socialLinks: [PersonSocialLink]

    private enum CodingKeys: String, CodingKey {
        case summary
        case bornAt
        case diedAt
        case birthPlace
        case knownFor
        case creditTypes = "CreditType"
        case external = "External"
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        summary = try? container.decodeIfPresent(String.self, forKey: .summary)
        bornAt = try? container.decodeIfPresent(String.self, forKey: .bornAt)
        diedAt = try? container.decodeIfPresent(String.self, forKey: .diedAt)
        birthPlace = try? container.decodeIfPresent(String.self, forKey: .birthPlace)
        knownFor = try? container.decodeIfPresent(String.self, forKey: .knownFor)
        creditTypes = container.decodeCompactArrayIfPresent(CreditType.self, forKey: .creditTypes)?.map(\.type) ?? []

        let links = container.decodeCompactArrayIfPresent(External.self, forKey: .external)?.compactMap(\.link) ?? []
        // One link per network, so an account listed twice is one button.
        socialLinks = links.reduce(into: []) { unique, link in
            if !unique.contains(where: { $0.network == link.network }) {
                unique.append(link)
            }
        }
    }

    private struct CreditType: Decodable {
        let type: String
    }

    /// The fields of an entry are not known, only that it stands for a profile on a social network. So the entry is
    /// read by its values: a web address, or else the name of a network next to a handle.
    private struct External: Decodable {
        let link: PersonSocialLink?

        init(from decoder: Decoder) throws {
            let fields = try decoder.singleValueContainer().decode([String: LossyText].self).compactMapValues(\.value)
            let values = fields.sorted { $0.key < $1.key }.map(\.value)
            if let link = values.lazy.compactMap({ PersonSocialLink(address: $0) }).first {
                self.link = link
                return
            }
            let network = values.lazy.compactMap { PersonSocialNetwork(rawValue: $0.lowercased()) }.first
            let handle = ["handle", "username", "value", "id", "key"].lazy
                .compactMap { fields[$0] }
                .first { PersonSocialNetwork(rawValue: $0.lowercased()) == nil }
            link = network.flatMap { network in
                handle.flatMap { PersonSocialLink(network: network, handle: $0) }
            }
        }
    }

    private struct LossyText: Decodable {
        let value: String?

        init(from decoder: Decoder) throws {
            value = try? decoder.singleValueContainer().decode(String.self)
        }
    }
}

nonisolated extension PersonDetails {
    init?(discoverPerson person: PlexDiscoverPerson) {
        self.init(
            role: person.role,
            biography: person.summary,
            birthDate: person.bornAt.flatMap(CalendarDay.init(iso8601:)),
            deathDate: person.diedAt.flatMap(CalendarDay.init(iso8601:)),
            birthPlace: person.birthPlace,
            socialLinks: person.socialLinks,
        )
    }
}

private nonisolated extension PlexDiscoverPerson {
    var role: PersonRole? {
        switch knownFor?.lowercased() {
        case "acting": .actor
        case "directing": .director
        case "production": .producer
        case "writing": .writer
        default: creditTypes.lazy.compactMap { PersonRole(rawValue: $0) }.first
        }
    }
}
