import Foundation

/// The answer of a GraphQL operation with one root field, whose value is `Value`.
nonisolated struct PlexGraphQLResponse<Value: Decodable>: Decodable {
    /// Nil when the server answered null, alone or with errors. A partial answer has both a value and errors.
    let value: Value?
    let hasErrors: Bool
    let errorMessage: String?

    private enum CodingKeys: String, CodingKey {
        case data, errors
    }

    private struct RootKey: CodingKey {
        let stringValue: String
        let intValue: Int? = nil

        init(stringValue: String) {
            self.stringValue = stringValue
        }

        init?(intValue _: Int) {
            nil
        }
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let errors = container.decodeCompactArrayIfPresent(PlexGraphQLError.self, forKey: .errors) ?? []
        hasErrors = !errors.isEmpty
        errorMessage = errors.lazy.compactMap(\.message).first { !$0.isBlank }
        var value: Value?
        do {
            let data = try container.nestedContainer(keyedBy: RootKey.self, forKey: .data)
            value = try data.allKeys.first.flatMap { try data.decodeIfPresent(Value.self, forKey: $0) }
        } catch {
            guard hasErrors else { throw error }
        }
        self.value = value
    }
}

nonisolated struct PlexGraphQLError: Decodable {
    let message: String?
}

nonisolated struct PlexCommunityConnection<Node: Decodable>: Decodable {
    let nodes: [Node]
    /// Nil on the last page.
    let nextCursor: String?

    private enum CodingKeys: String, CodingKey {
        case nodes, pageInfo
    }

    private struct PageInfo: Decodable {
        let endCursor: String?
        let hasNextPage: Bool?
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        // Without the list this is no empty page but no answer.
        guard let nodes = try container.decodeLossyArrayIfPresent(Node?.self, forKey: .nodes) else {
            throw DecodingError.dataCorruptedError(forKey: .nodes, in: container, debugDescription: "No nodes")
        }
        self.nodes = nodes.compactMap(\.self)
        let pageInfo = try? container.decodeIfPresent(PageInfo.self, forKey: .pageInfo)
        nextCursor = pageInfo?.hasNextPage == true ? pageInfo?.endCursor : nil
    }
}

/// Moderation state. Plex shows a pending text to its author only.
nonisolated enum PlexCommunityStatus: String {
    case pending = "PENDING"
    case published = "PUBLISHED"
    case rejected = "REJECTED"
}

/// Someone's activity on a title. Only the reviews among them have a message.
nonisolated struct PlexCommunityActivity: Decodable {
    let id: String
    let date: Date?
    let isMuted: Bool
    let user: PlexCommunityUser
    let rating: Double?
    let hasSpoilers: Bool
    let message: String?
    let status: PlexCommunityStatus?

    private enum CodingKeys: String, CodingKey {
        case id, date, isMuted, userV2, reviewRating, hasSpoilers, message, status
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        // A rating without a text is requested without any field.
        message = container.lenientValue(String.self, forKey: .message)
        id = try container.decode(PlexLenient<String>.self, forKey: .id).value
        date = container.lenientValue(String.self, forKey: .date).flatMap(PlexCommunityDate.date)
        isMuted = container.lenientValue(Bool.self, forKey: .isMuted) ?? false
        user = try container.decode(PlexCommunityUser.self, forKey: .userV2)
        rating = container.lenientValue(String.self, forKey: .reviewRating).flatMap(Double.init)
        // An unreadable flag hides the text rather than spoiling the title.
        hasSpoilers = container.contains(.hasSpoilers)
            ? container.lenientValue(Bool.self, forKey: .hasSpoilers) ?? true
            : false
        status = container.lenientValue(String.self, forKey: .status).flatMap(PlexCommunityStatus.init)
    }
}

/// A node of the reviews of a title. The kinds without a text, and those Plex adds later, have no review.
nonisolated struct PlexCommunityReviewNode: Decodable {
    private static let reviewTypes: Set = ["ActivityReview", "ActivityWatchReview"]

    let review: PlexCommunityActivity?

    private enum CodingKeys: String, CodingKey {
        case typename = "__typename"
    }

    init(from decoder: Decoder) throws {
        let type = try decoder.container(keyedBy: CodingKeys.self).decode(String.self, forKey: .typename)
        review = Self.reviewTypes.contains(type) ? try PlexCommunityActivity(from: decoder) : nil
    }
}

nonisolated struct PlexCommunityUser: Decodable {
    let id: String
    let name: String
    let avatarURL: URL?
    /// The profile blocked or muted this user, or may not see them.
    let isConcealed: Bool

    private enum CodingKeys: String, CodingKey {
        case id, username, displayName, avatar, isBlocked, isMuted, isHidden
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(PlexLenient<String>.self, forKey: .id).value
        isConcealed = [CodingKeys.isBlocked, .isMuted, .isHidden].contains { key in
            container.lenientValue(Bool.self, forKey: key) ?? false
        }
        name = [CodingKeys.displayName, .username]
            .compactMap { container.lenientValue(String.self, forKey: $0) }
            .first { !$0.isBlank } ?? ""
        avatarURL = container.lenientValue(String.self, forKey: .avatar).flatMap(URL.init(webAddress:))
    }
}

/// The reviews of professional critics in the metadata of an item on a Plex server.
nonisolated struct PlexReviewMediaContainer: Decodable {
    let reviews: [PlexReview]

    private enum CodingKeys: String, CodingKey {
        case mediaContainer = "MediaContainer"
    }

    private struct MediaContainer: Decodable {
        let items: [Item]

        private enum CodingKeys: String, CodingKey {
            case metadata = "Metadata"
        }

        init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            items = container.decodeCompactArrayIfPresent(Item.self, forKey: .metadata) ?? []
        }
    }

    private struct Item: Decodable {
        let reviews: [PlexReview]

        private enum CodingKeys: String, CodingKey {
            case reviews = "Review"
        }

        init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            reviews = container.decodeCompactArrayIfPresent(PlexReview.self, forKey: .reviews) ?? []
        }
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        reviews = try container.decode(MediaContainer.self, forKey: .mediaContainer).items.flatMap(\.reviews)
    }
}

nonisolated struct PlexReview: Decodable {
    let id: String?
    let critic: String?
    let publication: String?
    let text: String?
    let image: String?
    let link: URL?

    private enum CodingKeys: String, CodingKey {
        case id, tag, source, text, image, link
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = container.lenientValue(String.self, forKey: .id)
        critic = container.lenientValue(String.self, forKey: .tag)
        publication = container.lenientValue(String.self, forKey: .source)
        text = container.lenientValue(String.self, forKey: .text)
        image = container.lenientValue(String.self, forKey: .image)
        link = container.lenientValue(String.self, forKey: .link).flatMap(URL.init(webAddress:))
    }
}

nonisolated enum PlexCommunityDate {
    /// ISO 8601, with or without fractional seconds.
    static func date(from value: String) -> Date? {
        (try? Date.ISO8601FormatStyle(includingFractionalSeconds: true).parse(value))
            ?? (try? Date.ISO8601FormatStyle().parse(value))
    }
}

private nonisolated extension KeyedDecodingContainer {
    /// Nil when the value is missing, null or of an unexpected type.
    func lenientValue<Value: PlexLenientDecodable>(_: Value.Type, forKey key: Key) -> Value? {
        (try? decodeIfPresent(PlexLenient<Value>.self, forKey: key))?.value
    }
}

private nonisolated extension URL {
    /// Only addresses a browser opens: these come from other people.
    init?(webAddress: String) {
        guard let url = URL(string: webAddress), ["http", "https"].contains(url.scheme?.lowercased()),
              url.host() != nil
        else { return nil }
        self = url
    }
}

nonisolated extension String {
    var isBlank: Bool {
        allSatisfy(\.isWhitespace)
    }
}
