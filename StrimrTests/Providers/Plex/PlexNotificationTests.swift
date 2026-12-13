import Foundation
@testable import Strimr
import Testing

struct PlexNotificationTests {
    private func events(_ json: String, settledSessions: inout Set<String>) throws -> [MediaServerEvent] {
        try JSONDecoder().decode(PlexNotificationEnvelope.self, from: Data(json.utf8)).container
            .events(ownClientIdentifier: "strimr", settledSessions: &settledSessions)
    }

    private func events(_ json: String) throws -> [MediaServerEvent] {
        var settledSessions: Set<String> = []
        return try events(json, settledSessions: &settledSessions)
    }

    private func playing(state: String, client: String = "other") -> String {
        """
        {"NotificationContainer":{"type":"playing","size":1,"PlaySessionStateNotification":[
        {"sessionKey":"1","clientIdentifier":"\(client)","ratingKey":"10","viewOffset":1000,"state":"\(state)"}
        ]}}
        """
    }

    @Test func `processed and deleted timeline entries map to media events, intermediate states to none`() throws {
        let json = """
        {"NotificationContainer":{"type":"timeline","size":4,"TimelineEntry":[
        {"identifier":"com.plexapp.plugins.library","sectionID":"1","itemID":"10","type":1,"state":5},
        {"identifier":"com.plexapp.plugins.library","sectionID":"1","itemID":11,"type":1,"state":5},
        {"identifier":"com.plexapp.plugins.library","sectionID":"1","itemID":"12","type":1,"state":3},
        {"identifier":"com.plexapp.plugins.library","sectionID":"1","itemID":"13","type":1,"state":9}
        ]}}
        """

        #expect(try events(json) == [.mediaDeleted(itemIDs: ["13"]), .mediaChanged(itemIDs: ["10", "11"])])
    }

    private let settled: [MediaServerEvent] = [.mediaChanged(itemIDs: ["10"]), .watchStateChanged]

    @Test func `playback of another client changes its item and the watch state once it pauses or stops`() throws {
        #expect(try events(playing(state: "stopped")) == settled)
        #expect(try events(playing(state: "paused")) == settled)
        #expect(try events(playing(state: "playing")).isEmpty)
        #expect(try events(playing(state: "stopped", client: "strimr")).isEmpty)
    }

    @Test func `a session that stays paused changes the watch state once`() throws {
        var settledSessions: Set<String> = []

        #expect(try events(playing(state: "paused"), settledSessions: &settledSessions) == settled)
        #expect(try events(playing(state: "paused"), settledSessions: &settledSessions).isEmpty)
        #expect(try events(playing(state: "playing"), settledSessions: &settledSessions).isEmpty)
        #expect(try events(playing(state: "stopped"), settledSessions: &settledSessions) == settled)
    }

    @Test func `other notifications map to no event`() throws {
        let json = """
        {"NotificationContainer":{"type":"activity","size":1,"ActivityNotification":[{"event":"ended","uuid":"a"}]}}
        """

        #expect(try events(json).isEmpty)
    }

    @Test func `the socket request uses the websocket scheme of the server connection`() {
        func url(_ base: String) -> String? {
            PlexServerEventService.request(snapshot: PlexAPIContext.ServerAccessSnapshot(
                serverIdentifier: "server",
                baseURL: URL(string: base)!,
                authToken: "token",
                clientIdentifier: "strimr",
                generation: 0,
            )).url?.absoluteString
        }

        #expect(url("https://plex.example.com:32400") == "wss://plex.example.com:32400/:/websockets/notifications")
        #expect(url("http://192.168.1.2:32400") == "ws://192.168.1.2:32400/:/websockets/notifications")
    }
}
