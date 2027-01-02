import Foundation
@testable import Strimr
import Testing

@MainActor
struct JellyfinPersonTests {
    private let connection = JellyfinConnection(
        baseURL: URL(string: "https://jellyfin.example.test")!,
        serverID: "server-1",
        serverName: "Server",
        serverVersion: "12.4.0",
        userID: "user-1",
        username: "user",
    )

    private func adapter(context: JellyfinAPIContext) -> JellyfinMediaServiceAdapter {
        JellyfinMediaServiceAdapter(context: context, server: ServerIdentity(provider: .jellyfin, id: "server-1"))
    }

    @Test func `a person is loaded as an item and keeps its photo`() async throws {
        let response = try HTTPStub.Response.fixture("jellyfin-person")
        let stub = HTTPStub { _ in response }
        let context = JellyfinAPIContext(session: stub.session)
        context.configure(connection: connection, token: "token")

        let person = try await adapter(context: context).person(id: "person-1")

        #expect(person.id == "person-1")
        #expect(person.name == "Example Actor")
        #expect(person.thumbPath == "jellyfin-artwork://person-1/Primary?tag=person-tag")
        #expect(stub.requests.count == 1)
        let request = try #require(stub.requests.first)
        #expect(request.httpMethod == "GET")
        #expect(request.url?.path() == "/Items/person-1")
        #expect(request.url?.query() == "userId=user-1")
    }

    @Test func `loading a person without a session asks to sign in`() async {
        let stub = HTTPStub()
        let context = JellyfinAPIContext(session: stub.session)

        await #expect(throws: JellyfinAPIError.authenticationRequired) {
            try await adapter(context: context).person(id: "person-1")
        }
        #expect(stub.requests.isEmpty)
    }

    @Test func `cast entries keep their own photo tag`() throws {
        let item = try Fixtures.decode(JellyfinItem.self, from: "jellyfin-movie-cast")
        let people = try #require(item.people)

        #expect(people.map(\.role) == ["Example Role", ""])
        #expect(people.map(\.primaryImageTag) == ["cast-tag", nil])
        #expect(people.map { Person(jellyfinPerson: $0).thumbPath } == [
            "jellyfin-artwork://person-1/Primary?tag=cast-tag",
            nil,
        ])
    }

    @Test func `a person loaded as an item brings the biography`() async throws {
        let stub = HTTPStub { request in
            guard request.url?.path() == "/Items/person-1" else { return .status(404) }
            return .json(#"{"Id": "person-1", "Name": "Jane Doe", "Overview": "Jane Doe is an actor."}"#)
        }
        let context = JellyfinAPIContext(session: stub.session)
        context.configure(connection: connection, token: "token")
        let service = adapter(context: context)

        let person = try await service.person(id: "person-1")

        #expect(person.name == "Jane Doe")
        #expect(try await service.personDetails(for: person)?.biography == "Jane Doe is an actor.")
    }
}
