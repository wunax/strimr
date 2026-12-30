import Foundation
@testable import Strimr
import Testing

@MainActor
struct CachedPersonDetailsTests {
    private final class PersonService: FakeMediaService {
        var answer: Result<PersonDetails?, any Error> = .success(nil)
        /// Holds the next request, which still gives the answer from when it was asked.
        var gate: Gate?

        override func personDetails(for _: Person) async throws -> PersonDetails? {
            let answer = answer
            if let gate {
                self.gate = nil
                await gate.pass()
            }
            return try answer.get()
        }
    }

    private let database: TestOfflineDatabase
    private let base = PersonService()
    private let service: CachedDetailService

    init() throws {
        database = try TestOfflineDatabase()
        service = CachedDetailService(
            base: base,
            policy: OfflineCachePolicy(
                owner: MediaOwner(server: ServerIdentity(provider: .plex, id: "person-cache-server"), userID: "user-1"),
                store: database.makeStore(),
                coordinator: .shared,
            ),
        )
    }

    private func biography(cloudID: String? = "cloud-1") async throws -> String? {
        let person = Person(id: "person-1", name: "Jane Doe", thumbPath: nil, cloudID: cloudID)
        return try await service.personDetails(for: person)?.biography
    }

    private func answer(_ biography: String?) {
        base.answer = .success(PersonDetails(biography: biography))
    }

    private func fail() {
        base.answer = .failure(URLError(.timedOut))
    }

    @Test func `a failure keeps the last answer`() async throws {
        answer("First")
        _ = try await biography()

        fail()

        #expect(try await biography() == "First")
        #expect(try await biography() == "First")
    }

    @Test func `an answer without details clears the last one`() async throws {
        answer("First")
        _ = try await biography()

        answer(nil)
        #expect(try await biography() == nil)

        fail()
        await #expect(throws: URLError.self) { try await biography() }
    }

    @Test(arguments: ["Old", nil])
    func `a cancelled request does not replace a newer answer`(cancelledAnswer: String?) async throws {
        let gate = Gate()
        base.gate = gate
        answer(cancelledAnswer)
        let cancelled = Task { try await biography() }
        await gate.arrived()
        cancelled.cancel()

        answer("New")
        _ = try await biography()
        gate.open()
        _ = await cancelled.result

        fail()
        #expect(try await biography() == "New")
    }

    @Test func `a person without a plex.tv ID leaves the last answer alone`() async throws {
        answer("First")
        _ = try await biography()

        answer(nil)
        #expect(try await biography(cloudID: nil) == nil)

        fail()
        #expect(try await biography() == "First")
    }

    @Test func `a rematched person does not get the previous biography`() async throws {
        answer("First")
        _ = try await biography()

        fail()

        await #expect(throws: URLError.self) { try await biography(cloudID: "cloud-2") }
    }
}
