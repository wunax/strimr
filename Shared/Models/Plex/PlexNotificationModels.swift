import Foundation

/// Message of the `/:/websockets/notifications` socket.
nonisolated struct PlexNotificationEnvelope: Decodable, Sendable {
    let container: PlexNotificationContainer

    private enum CodingKeys: String, CodingKey {
        case container = "NotificationContainer"
    }
}

nonisolated struct PlexNotificationContainer: Decodable, Sendable {
    let type: String
    let timelineEntries: [PlexTimelineEntry]
    let playSessionStates: [PlexPlaySessionState]

    private enum CodingKeys: String, CodingKey {
        case type
        case timelineEntries = "TimelineEntry"
        case playSessionStates = "PlaySessionStateNotification"
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        type = try container.decode(String.self, forKey: .type)
        timelineEntries = container.decodeCompactArrayIfPresent(PlexTimelineEntry.self, forKey: .timelineEntries) ?? []
        playSessionStates = container
            .decodeCompactArrayIfPresent(PlexPlaySessionState.self, forKey: .playSessionStates) ?? []
    }
}

nonisolated struct PlexTimelineEntry: Decodable, Sendable {
    static let libraryIdentifier = "com.plexapp.plugins.library"
    static let processedState = 5
    static let deletedState = 9

    let identifier: String?
    let itemID: PlexLenient<String>
    let state: Int
}

nonisolated struct PlexPlaySessionState: Decodable, Sendable {
    let sessionKey: PlexLenient<String>
    let clientIdentifier: String?
    let ratingKey: PlexLenient<String>?
    let state: String

    var isSettled: Bool {
        ["paused", "stopped"].contains(state)
    }
}

nonisolated extension PlexNotificationContainer {
    /// - Parameters:
    ///   - ownClientIdentifier: Playback of this app is skipped, as the player already reports it.
    ///   - settledSessions: Sessions already seen paused or stopped. The server repeats the state of a paused
    ///     session every few seconds, and only the change counts.
    func events(ownClientIdentifier: String, settledSessions: inout Set<String>) -> [MediaServerEvent] {
        var events: [MediaServerEvent] = []
        let entries = timelineEntries
            .filter { ($0.identifier ?? PlexTimelineEntry.libraryIdentifier) == PlexTimelineEntry.libraryIdentifier }
        let changed = Set(entries.filter { $0.state == PlexTimelineEntry.processedState }.map(\.itemID.value))
        let deleted = Set(entries.filter { $0.state == PlexTimelineEntry.deletedState }.map(\.itemID.value))
        if !deleted.isEmpty {
            events.append(.mediaDeleted(itemIDs: deleted))
        }
        if !changed.isEmpty {
            events.append(.mediaChanged(itemIDs: changed))
        }
        // Reloading on every progress tick would be wasted: the home rows only need the position playback ends at.
        var hasNewlySettledSession = false
        var settledItemIDs: Set<String> = []
        for session in playSessionStates where session.clientIdentifier != ownClientIdentifier {
            if !session.isSettled {
                settledSessions.remove(session.sessionKey.value)
            } else if settledSessions.insert(session.sessionKey.value).inserted {
                hasNewlySettledSession = true
                if let ratingKey = session.ratingKey?.value {
                    settledItemIDs.insert(ratingKey)
                }
            }
        }
        if !settledItemIDs.isEmpty {
            events.append(.mediaChanged(itemIDs: settledItemIDs))
        }
        if hasNewlySettledSession {
            events.append(.watchStateChanged)
        }
        return events
    }
}
