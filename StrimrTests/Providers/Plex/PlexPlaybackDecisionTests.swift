import Foundation
@testable import Strimr
import Testing

@MainActor
struct PlexPlaybackDecisionTests {
    private static let decisionPath = "/video/:/transcode/universal/decision"

    @Test func `asks for a decision on the version that is left`() async throws {
        let (plan, decisions) = try await prepare(ratingKey: "103")

        let query = try #require(decisions.first)
        let session = try #require(query["X-Plex-Session-Identifier"])
        #expect(decisions.count == 1)
        #expect(query["path"] == "/library/metadata/103")
        #expect(query["mediaIndex"] == "1")
        #expect(query["partIndex"] == "0")
        #expect(query["session"] == session)
        #expect(query["directPlay"] == "1")
        #expect(plan.url.path() == "/library/parts/305/1700000005/file.mkv")
        #expect(plan.url.query()?.contains("X-Plex-Session-Identifier=\(session)") == true)
    }

    @Test func `opens a title without a deleted version right away`() async throws {
        let (plan, decisions) = try await prepare(ratingKey: "101")

        #expect(decisions.isEmpty)
        #expect(plan.url.query() == "X-Plex-Token=test-token")
    }

    private func prepare(ratingKey: String) async throws -> (plan: PlaybackPlan, decisions: [[String: String]]) {
        let metadata = try Self.metadata(ratingKey: ratingKey)
        let stub = HTTPStub { request in
            request.url?.path().hasPrefix("/library/metadata") == true ? .json(metadata) : .status(200)
        }
        let context = PlexAPIContext(session: stub.session)
        let serverID = "test-\(UUID().uuidString)"
        defer { Self.forgetConnections(of: serverID) }
        try await context.selectServer(
            PlexCloudResource(name: "Test", clientIdentifier: serverID, accessToken: "test-token", connections: nil),
            customURL: #require(URL(string: "https://plex.example.com:32400")),
        )
        let server = ServerIdentity(provider: .plex, id: serverID)

        let plan = try await PlexMediaServiceAdapter(context: context, server: server).prepare(
            media: MediaItem.make(id: ratingKey, server: server),
            resume: false,
            quality: .original,
            trackPreference: nil,
            version: .automatic,
            startingAt: nil,
        )

        let decisions = stub.requests.compactMap(\.url).filter { $0.path() == Self.decisionPath }.map { url in
            let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
            return Dictionary(items.map { ($0.name, $0.value ?? "") }, uniquingKeysWith: { first, _ in first })
        }
        return (plan, decisions)
    }

    private static func metadata(ratingKey: String) throws -> Data {
        let fixture = try JSONSerialization.jsonObject(with: Fixtures.data("plex-movie-versions")) as? [String: Any]
        let container = try #require(fixture?["MediaContainer"] as? [String: Any])
        let items = try #require(container["Metadata"] as? [[String: Any]])
        let item = try #require(items.first { $0["ratingKey"] as? String == ratingKey })
        return try JSONSerialization.data(withJSONObject: ["MediaContainer": ["size": 1, "Metadata": [item]]])
    }

    /// The context saves the address of each server it selects.
    private static func forgetConnections(of serverID: String) {
        let keychain = Keychain(service: Bundle.main.bundleIdentifier!)
        for prefix in ["strimr.plex.connection", "strimr.plex.customConnection"] {
            try? keychain.deleteValue(forKey: "\(prefix).\(serverID)")
        }
    }
}
