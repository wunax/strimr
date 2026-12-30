import Foundation
@testable import Strimr
import Testing

@MainActor
struct JellyfinPersonTests {
    private let connection = JellyfinConnection(
        baseURL: URL(string: "https://jellyfin.example.test")!,
        serverID: "server-1",
        serverName: "Server",
        serverVersion: "10.10.0",
        userID: "user-1",
        username: "user",
    )

    /// `/Persons` takes a name, so an ID never finds anyone there.
    @Test func `a person is loaded as an item of the user`() async throws {
        let stub = HTTPStub { request in
            guard request.url?.path() == "/Users/user-1/Items/person-1" else { return .status(404) }
            return .json(#"{"Id": "person-1", "Name": "Jane Doe", "Overview": "Jane Doe is an actor."}"#)
        }
        let context = JellyfinAPIContext(session: stub.session)
        context.configure(connection: connection, token: "token")
        let service = JellyfinMediaServiceAdapter(
            context: context,
            server: ServerIdentity(provider: .jellyfin, id: "server-1"),
        )

        let person = try await service.person(id: "person-1")

        #expect(person.name == "Jane Doe")
        #expect(try await service.personDetails(for: person)?.biography == "Jane Doe is an actor.")
    }
}
