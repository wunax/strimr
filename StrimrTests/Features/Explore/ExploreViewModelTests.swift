import Foundation
@testable import Strimr
import Testing

@MainActor
struct ExploreViewModelTests {
    /// Holds a call until it is opened, and tells when the call arrived.
    private final class Gate {
        private var isOpen = false
        private var hasArrived = false
        private var waiters: [CheckedContinuation<Void, Never>] = []
        private var arrivals: [CheckedContinuation<Void, Never>] = []

        func pass() async {
            hasArrived = true
            arrivals.forEach { $0.resume() }
            arrivals = []
            guard !isOpen else { return }
            await withCheckedContinuation { waiters.append($0) }
        }

        func arrived() async {
            guard !hasArrived else { return }
            await withCheckedContinuation { arrivals.append($0) }
        }

        func open() {
            isOpen = true
            waiters.forEach { $0.resume() }
            waiters = []
        }
    }

    private final class HubSource: ExploreSource {
        let id: ExploreSourceID
        let rows: [ExploreRowID] = []
        let watchlist: ExploreWatchlist?
        let hasHubs = true
        let gate = Gate()

        init(_ id: ExploreSourceID, watchlist: [ExploreItem] = []) {
            self.id = id
            self.watchlist = ExploreWatchlist(fetch: { watchlist }, mutate: { _, _ in })
        }

        func fetchRow(_: ExploreRowID, page _: Int) async throws -> ExplorePage {
            ExplorePage(items: [])
        }

        func fetchHubs() async throws -> [ExploreHub] {
            await gate.pass()
            return [ExploreHub(id: "\(id.rawValue)-hub", title: "Hub", page: ExplorePage(items: [.make(source: id)]))]
        }

        func search(_: String) async throws -> [ExploreItem] {
            []
        }
    }

    private final class Provider: ExploreActiveSourceProvider {
        var activeSource: (any ExploreSource)?
        let failedSources: Set<ExploreSourceID> = []
        let hasConnectedSources = true

        func retryFailedSources() async {}
    }

    private func makeViewModel(provider: Provider) -> ExploreViewModel {
        let defaults = UserDefaults(suiteName: "ExploreViewModelTests.\(UUID().uuidString)")!
        return ExploreViewModel(registry: provider, seerrStore: SeerrStore(userDefaults: defaults))
    }

    @Test func `a load cancelled by another source is redone once its source is active again`() async {
        let plex = HubSource(.plex)
        let seerr = HubSource(.seerr)
        let provider = Provider()
        let viewModel = makeViewModel(provider: provider)

        provider.activeSource = plex
        let plexLoad = Task { await viewModel.loadIfNeeded() }
        await plex.gate.arrived()

        provider.activeSource = seerr
        let seerrLoad = Task { await viewModel.loadIfNeeded() }
        await seerr.gate.arrived()

        provider.activeSource = plex
        plex.gate.open()
        seerr.gate.open()
        await plexLoad.value
        await seerrLoad.value

        #expect(viewModel.rails.map(\.id) == ["plex:hub:plex-hub"])
    }

    @Test func `a source shows no rails before its own load completes`() async {
        let plex = HubSource(.plex)
        let seerr = HubSource(.seerr, watchlist: [.make(source: .seerr)])
        let provider = Provider()
        let viewModel = makeViewModel(provider: provider)
        plex.gate.open()

        provider.activeSource = plex
        await viewModel.loadIfNeeded()
        try? await seerr.watchlist?.load()
        provider.activeSource = seerr

        #expect(viewModel.rails.isEmpty)
    }
}
