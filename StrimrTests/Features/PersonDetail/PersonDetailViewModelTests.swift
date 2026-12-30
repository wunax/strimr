import Foundation
@testable import Strimr
import Testing

@MainActor
struct PersonDetailViewModelTests {
    enum Request: CaseIterable {
        case person, artwork, details, media
    }

    /// Answers every request with the number of times it was asked, and can hold the first one back.
    private final class PersonService: FakeMediaService {
        let gate = Gate()
        private let held: Request?
        private let failsDetails: Bool
        private var counts: [Request: Int] = [:]

        init(holding held: Request? = nil, failsDetails: Bool = false) {
            self.held = held
            self.failsDetails = failsDetails
        }

        private func answer(_ request: Request) async -> String {
            let count = counts[request, default: 0] + 1
            counts[request] = count
            if request == held, count == 1 {
                await gate.pass()
            }
            return String(count)
        }

        override func person(id: String) async throws -> Person {
            await Person(id: id, name: answer(.person), thumbPath: "photo")
        }

        override func artwork(path _: String?, width _: Int?, height _: Int?) async throws -> ArtworkResource? {
            await .data(Data(answer(.artwork).utf8))
        }

        override func personDetails(for _: Person) async throws -> PersonDetails? {
            let biography = await answer(.details)
            guard !failsDetails else { throw URLError(.timedOut) }
            return PersonDetails(biography: biography)
        }

        override func personMedia(id _: String) async throws -> [MediaDisplayItem] {
            let server = ServerIdentity(provider: .jellyfin, id: "server-1")
            return await [.playable(.make(id: answer(.media), server: server))]
        }
    }

    private func viewModel(_ service: PersonService) -> PersonDetailViewModel {
        PersonDetailViewModel(
            person: Person(id: "person-1", name: "Initial", thumbPath: nil),
            services: .fake(service),
        )
    }

    @Test func `the titles do not wait for the details`() async {
        let service = PersonService(holding: .details)
        let viewModel = viewModel(service)

        let load = Task { await viewModel.load() }
        await service.gate.arrived()
        // Bounded, so titles that never come fail the test instead of hanging it.
        for _ in 0 ..< 1000 where viewModel.items.isEmpty || viewModel.isLoading {
            await Task.yield()
        }

        #expect(viewModel.items.map(\.id) == ["1"])
        #expect(!viewModel.isLoading)
        #expect(viewModel.details == nil)

        service.gate.open()
        await load.value
        #expect(viewModel.details?.biography == "1")
    }

    @Test func `failed details leave the page without an error`() async {
        let viewModel = viewModel(PersonService(failsDetails: true))

        await viewModel.load()

        #expect(viewModel.person.name == "1")
        #expect(viewModel.items.map(\.id) == ["1"])
        #expect(viewModel.details == nil)
        #expect(viewModel.personErrorMessage == nil)
        #expect(viewModel.mediaErrorMessage == nil)
    }

    @Test(arguments: Request.allCases, [true, false])
    func `coming back while an earlier load unwinds loads again`(held: Request, isCancelled: Bool) async {
        let service = PersonService(holding: held)
        let viewModel = viewModel(service)
        let earlier = Task { await viewModel.load() }
        await service.gate.arrived()
        if isCancelled {
            earlier.cancel()
        }

        await viewModel.load()
        let published = Published(viewModel)
        service.gate.open()
        await earlier.value

        #expect(published.isComplete)
        #expect(Published(viewModel) == published)
        #expect(!viewModel.isLoading)
    }

    @Test func `a completed page is not loaded again`() async {
        let viewModel = viewModel(PersonService())

        await viewModel.load()
        await viewModel.load()

        #expect(viewModel.items.map(\.id) == ["1"])
    }

    private struct Published: Equatable {
        let name: String
        let image: Data?
        let biography: String?
        let items: [String]

        @MainActor init(_ viewModel: PersonDetailViewModel) {
            name = viewModel.person.name
            image = if case let .data(data) = viewModel.imageResource {
                data
            } else {
                nil
            }
            biography = viewModel.details?.biography
            items = viewModel.items.map(\.id)
        }

        var isComplete: Bool {
            name != "Initial" && image != nil && biography != nil && !items.isEmpty
        }
    }
}
