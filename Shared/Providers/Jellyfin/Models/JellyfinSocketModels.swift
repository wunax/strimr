import Foundation

/// Message of the `/socket` websocket.
nonisolated enum JellyfinSocketMessage: Decodable, Sendable {
    case userDataChanged(itemIDs: Set<String>)
    case libraryChanged(JellyfinLibraryChange)
    case other

    /// The server asks for it at least every 60 s and otherwise treats the socket as lost.
    static let keepAlive = #"{"MessageType":"KeepAlive"}"#

    private enum CodingKeys: String, CodingKey {
        case type = "MessageType"
        case data = "Data"
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        switch try container.decode(String.self, forKey: .type) {
        case "UserDataChanged":
            let change = try container.decode(JellyfinUserDataChange.self, forKey: .data)
            self = .userDataChanged(itemIDs: Set(change.userDataList.map(\.itemID)))
        case "LibraryChanged":
            self = try .libraryChanged(container.decode(JellyfinLibraryChange.self, forKey: .data))
        default:
            self = .other
        }
    }

    var events: [MediaServerEvent] {
        switch self {
        case let .userDataChanged(itemIDs):
            // The server sends it when a playback starts or ends and for a watched or favorite change, not for
            // every progress report.
            return itemIDs.isEmpty ? [] : [.mediaChanged(itemIDs: itemIDs), .watchStateChanged]
        case let .libraryChanged(change):
            var events: [MediaServerEvent] = []
            if !change.itemsRemoved.isEmpty {
                events.append(.mediaDeleted(itemIDs: Set(change.itemsRemoved)))
            }
            // An added episode is not on its series page yet, its season is.
            let changed = Set(change.itemsAdded + change.itemsUpdated + change.foldersAddedTo)
            if !changed.isEmpty {
                events.append(.mediaChanged(itemIDs: changed))
            }
            return events
        case .other:
            return []
        }
    }
}

nonisolated struct JellyfinUserDataChange: Decodable, Sendable {
    struct Entry: Decodable, Sendable {
        let itemID: String

        private enum CodingKeys: String, CodingKey {
            case itemID = "ItemId"
        }
    }

    let userDataList: [Entry]

    private enum CodingKeys: String, CodingKey {
        case userDataList = "UserDataList"
    }
}

nonisolated struct JellyfinLibraryChange: Decodable, Sendable {
    let itemsAdded: [String]
    let itemsUpdated: [String]
    let itemsRemoved: [String]
    let foldersAddedTo: [String]

    private enum CodingKeys: String, CodingKey {
        case itemsAdded = "ItemsAdded"
        case itemsUpdated = "ItemsUpdated"
        case itemsRemoved = "ItemsRemoved"
        case foldersAddedTo = "FoldersAddedTo"
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        itemsAdded = try container.decodeIfPresent([String].self, forKey: .itemsAdded) ?? []
        itemsUpdated = try container.decodeIfPresent([String].self, forKey: .itemsUpdated) ?? []
        itemsRemoved = try container.decodeIfPresent([String].self, forKey: .itemsRemoved) ?? []
        foldersAddedTo = try container.decodeIfPresent([String].self, forKey: .foldersAddedTo) ?? []
    }
}
