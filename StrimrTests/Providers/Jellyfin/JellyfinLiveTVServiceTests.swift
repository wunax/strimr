import Foundation
@testable import Strimr
import Testing

@MainActor
struct JellyfinLiveTVServiceTests {
    @Test func `a channel without a number falls back to its channel number`() async throws {
        let stub = HTTPStub { _ in
            .json(#"""
            {"Items": [
                {"Id": "a", "Name": "Alpha", "Number": "4", "ChannelNumber": "9"},
                {"Id": "b", "Name": "Beta", "ChannelNumber": "7"},
                {"Id": "c", "Name": "Gamma", "Number": ""}
            ], "TotalRecordCount": 3}
            """#)
        }
        let context = JellyfinAPIContext(session: stub.session)
        try context.configure(
            connection: JellyfinConnection(
                baseURL: #require(URL(string: "https://jellyfin.example.test")),
                serverID: "server-1",
                serverName: "Server",
                serverVersion: "10.10.0",
                userID: "user-1",
                username: "user",
            ),
            token: "token",
        )
        let service = JellyfinLiveTVService(
            context: context,
            server: ServerIdentity(provider: .jellyfin, id: "live-tv-number-test"),
        )

        let numbers = try await service.channels().map { "\($0.providerID)=\($0.number ?? "none")" }

        #expect(numbers == ["a=4", "b=7", "c=none"])
    }

    @Test(arguments: [
        ("2026-03-04T05:06:07.1234567Z", 1_772_600_767.123),
        ("2026-03-04T05:06:07.0000000Z", 1_772_600_767),
        ("2026-03-04T07:06:07.1234567+02:00", 1_772_600_767.123),
        ("2026-03-04T05:06:07Z", 1_772_600_767),
        ("2026-03-04T07:06:07+02:00", 1_772_600_767),
        ("2026-03-03T23:36:07-05:30", 1_772_600_767),
    ])
    func `dates are parsed with or without a fraction and with any offset`(
        value: String,
        expected: TimeInterval,
    ) throws {
        let date = try #require(JellyfinLiveTVService.date(value))

        #expect(abs(date.timeIntervalSince1970 - expected) < 0.0005)
    }

    @Test(arguments: [nil, "", "not a date", "2026-03-04T05:06:07"])
    func `missing and invalid dates are ignored`(value: String?) {
        #expect(JellyfinLiveTVService.date(value) == nil)
    }
}
