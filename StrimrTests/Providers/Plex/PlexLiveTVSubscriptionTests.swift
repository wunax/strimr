import Foundation
@testable import Strimr
import Testing

@MainActor
struct PlexLiveTVSubscriptionTests {
    private func episodeEntry() throws -> [String: Any] {
        let root = try #require(JSONSerialization
            .jsonObject(with: Fixtures.data("plex-livetv-subscription-template")) as? [String: Any])
        let container = try #require(root["MediaContainer"] as? [String: Any])
        let template = try #require((container["SubscriptionTemplate"] as? [[String: Any]])?.first)
        return try #require((template["MediaSubscription"] as? [[String: Any]])?.first)
    }

    private func values(_ query: [URLQueryItem]) -> [String: String] {
        Dictionary(query.map { ($0.name, $0.value ?? "") }, uniquingKeysWith: { first, _ in first })
    }

    @Test func `sends every template setting, including advanced and hidden ones`() throws {
        let query = try values(PlexLiveTVService.subscriptionQuery(
            entry: episodeEntry(),
            type: 4,
            targetLibraryID: "2",
            options: [:],
        ))
        #expect(query["prefs[oneShot]"] == "true")
        #expect(query["prefs[comskipMethod]"] == "0")
        #expect(query["prefs[recordPartials]"] == "true")
        #expect(query["prefs[lineupChannel]"] == "")
        #expect(query["type"] == "4")
        #expect(query["targetLibrarySectionID"] == "2")
        #expect(query["params[airingChannels]"] == "channel-1%3D001%2520Channel")
    }

    @Test func `the user's choices override the template values`() throws {
        let query = try values(PlexLiveTVService.subscriptionQuery(
            entry: episodeEntry(),
            type: 4,
            targetLibraryID: nil,
            options: ["startOffsetMinutes": "5"],
        ))
        #expect(query["prefs[startOffsetMinutes]"] == "5")
        #expect(query["prefs[minVideoQuality]"] == "0")
        #expect(query["targetLibrarySectionID"] == nil)
    }
}
