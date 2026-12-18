import Foundation
import Observation

/// Home of the active profile, aggregated over its servers. Each server is loaded on its own: a failing server is
/// simply absent and a server that comes online later only adds its own rows.
@MainActor
@Observable
final class HomeViewModel {
    private(set) var availableRows: [HomeRow] = []
    /// The home rows plus every row the user can add, for the settings.
    private(set) var editableRows: [HomeRow] = []
    var isLoading = false
    var errorMessage: String?

    private var rowsByServer: [ServerIdentity: [HomeRow]] = [:]
    private var catalogByServer: [ServerIdentity: [HomeRow]] = [:]
    private var libraryGroupOrder: [String] = []
    private(set) var loadedServers: Set<ServerIdentity> = []
    /// Pages of the hero at the top of the home; empty when it is off or has nothing to show.
    private(set) var heroSlides: [HomeHeroSlide] = []
    @ObservationIgnored private var featuredByServer: [ServerIdentity: [FeaturedCandidate]] = [:]
    @ObservationIgnored private var trendingCandidates: [FeaturedCandidate] = []
    @ObservationIgnored private var trendingTask: Task<Void, Never>?
    /// The day's selection is only saved once trending titles are in, or they could never take a place in it.
    @ObservationIgnored private var isTrendingPending = false
    @ObservationIgnored private var hasLoadedTrending = false
    /// Set by the home while the user is signed in to Seerr, whose trending titles the hero can show.
    @ObservationIgnored var seerrBaseURL: URL? {
        didSet {
            guard seerrBaseURL != oldValue else { return }
            trendingCandidates = []
            hasLoadedTrending = false
            guard heroSource == .discover, refreshGate.hasStartedInitialLoad else { return }
            loadTrending()
            rebuildHero()
        }
    }

    @ObservationIgnored private let now: () -> Date
    @ObservationIgnored private var loadedShownRowIDs: Set<String> = []

    @ObservationIgnored private let sessionManager: SessionManager
    @ObservationIgnored private let settingsManager: SettingsManager
    @ObservationIgnored private var loadTask: Task<Void, Never>?
    /// Full reloads are spaced out: in between, only the watching rows are refreshed.
    @ObservationIgnored private var refreshGate = AutomaticRefreshGate(debounceInterval: 15 * 60)
    @ObservationIgnored private var lastFailedServersRetry: Date?
    @ObservationIgnored private var watchingRowsTask: (servers: Set<ServerIdentity>, task: Task<Void, Never>)?
    /// Bumped by each full load, so watching rows requested before it do not overwrite its newer rows.
    @ObservationIgnored private var rowsLoadGeneration = 0
    @ObservationIgnored private var loadedContentRevisions: [ServerIdentity: Int] = [:]
    @ObservationIgnored private var contentRefreshTask: Task<Void, Never>?
    @ObservationIgnored private var loadedServerEventRevisions: [ServerIdentity: ServerEventRevision] = [:]
    @ObservationIgnored private var serverEventRefreshes: [ServerIdentity: Task<Void, Never>] = [:]
    /// Bumped by each load of a server, so the response of an older load does not overwrite a newer one.
    @ObservationIgnored private var serverLoadGenerations: [ServerIdentity: Int] = [:]
    @ObservationIgnored private var loadedConfigurations: [ServerIdentity: LoadConfiguration] = [:]
    @ObservationIgnored private var builtLibraryOrder: [LibraryIdentity] = []
    /// The player is drawn over the home, which stays alive: automatic refreshes wait, as closing the player reloads
    /// the played server anyway.
    @ObservationIgnored var isPlaybackActive = false {
        didSet {
            // Closing the player reloads only the played server; changes skipped meanwhile on others are caught up.
            guard oldValue, !isPlaybackActive else { return }
            refreshAfterContentChanges()
            refreshAfterServerEvents()
        }
    }

    /// Settings a server's home is loaded with: a change needs that server reloaded.
    private struct LoadConfiguration: Equatable {
        let hiddenLibraryIDs: Set<String>
        let includesPlaylists: Bool
        let mergesNextUp: Bool
        let loadsFeatured: Bool
    }

    private static let periodicRefreshInterval: Duration = .seconds(300)
    private static let serverEventRefreshInterval: Duration = .seconds(12)
    private static let failedServersRetryInterval: TimeInterval = 90

    init(sessionManager: SessionManager, settingsManager: SettingsManager, now: @escaping () -> Date = Date.init) {
        self.sessionManager = sessionManager
        self.settingsManager = settingsManager
        self.now = now
    }

    private var registry: ServerRegistry {
        sessionManager.registry
    }

    private var profileID: String {
        sessionManager.activeProfile?.id ?? ""
    }

    // MARK: - Rows

    var orderedRowsForEditing: [HomeRow] {
        let preferences = settingsManager.homeRowPreferences(profileID: profileID)
        return pinningOfflineDownloads(preferences.orderedRows(from: editableRows), preferences: preferences)
    }

    /// The rows on the home, in their order.
    var shownRowsForEditing: [HomeRow] {
        let isVisible = rowVisibility()
        return orderedRowsForEditing.filter { isVisible($0.id) }
    }

    /// Every editable row, grouped by library. Libraries keep the same order whatever rows are turned on.
    var rowGroups: [HomeRowGroup] {
        var groups: [HomeRowGroup] = []
        var groupIndexes: [String: Int] = [:]
        for row in orderedRowsForEditing {
            let groupID = Self.groupID(of: row)
            if let index = groupIndexes[groupID] {
                groups[index].rows.append(row)
            } else {
                groupIndexes[groupID] = groups.count
                groups.append(HomeRowGroup(
                    id: groupID,
                    libraryName: row.libraryName,
                    serverName: row.serverName,
                    isExcludedFromServerHome: row.isExcludedFromServerHome,
                    rows: [row],
                ))
            }
        }
        let rank = Dictionary(libraryGroupOrder.enumerated().map { ($1, $0) }, uniquingKeysWith: { first, _ in first })
        return groups.enumerated()
            .sorted { lhs, rhs in
                let left = rank[lhs.element.id] ?? .max
                let right = rank[rhs.element.id] ?? .max
                return left == right ? lhs.offset < rhs.offset : left < right
            }
            .map(\.element)
    }

    private static func groupID(of row: HomeRow) -> String {
        let server = row.hub.server ?? HomeRow.server(fromRowID: row.id)
        return [server?.provider.rawValue, server?.id, row.libraryName].compactMap(\.self).joined(separator: ":")
    }

    var rows: [HomeRow] {
        let preferences = settingsManager.homeRowPreferences(profileID: profileID)
        return pinningOfflineDownloads(preferences.visibleRows(from: availableRows), preferences: preferences)
            .map(preferences.styled)
    }

    var showsServerNames: Bool {
        registry.hasMultipleServers
    }

    /// The offline "Downloads" rows go first unless the user placed them somewhere else.
    private func pinningOfflineDownloads(_ rows: [HomeRow], preferences: HomeRowPreferences) -> [HomeRow] {
        #if os(tvOS)
            rows
        #else
            let placed = Set(preferences.orderedRowIDs)
            let pinned = rows.filter { CachedHomeService.isOfflineDownloadsRow($0) && !placed.contains($0.id) }
            guard !pinned.isEmpty else { return rows }
            let pinnedIDs = Set(pinned.map(\.id))
            return pinned + rows.filter { !pinnedIDs.contains($0.id) }
        #endif
    }

    func isRowVisible(_ rowID: String) -> Bool {
        rowVisibility()(rowID)
    }

    private func rowVisibility() -> (String) -> Bool {
        let preferences = settingsManager.homeRowPreferences(profileID: profileID)
        let onServerHome = Set(availableRows.map(\.id))
        return { preferences.isVisible($0, onServerHome: onServerHome.contains($0)) }
    }

    /// A row turned on goes to the end of the home.
    func setRowVisible(_ rowID: String, visible: Bool) {
        if visible {
            let shown = shownRowsForEditing.map(\.id).filter { $0 != rowID }
            saveOrder(shown: shown + [rowID])
        }
        settingsManager.setHomeRowVisibility(rowID, visible: visible, profileID: profileID)
    }

    func rowStyle(of row: HomeRow) -> HomeRowStyle {
        settingsManager.homeRowPreferences(profileID: profileID).style(of: row)
    }

    func setRowStyle(_ style: HomeRowStyle, of row: HomeRow) {
        settingsManager.setHomeRowStyle(style, of: row, profileID: profileID)
    }

    func moveRow(at index: Int, by offset: Int) {
        var shown = shownRowsForEditing.map(\.id)
        let destination = index + offset
        guard shown.indices.contains(index), shown.indices.contains(destination) else { return }
        let rowID = shown.remove(at: index)
        shown.insert(rowID, at: destination)
        saveOrder(shown: shown)
    }

    private func saveOrder(shown: [String]) {
        let shownIDs = Set(shown)
        let others = orderedRowsForEditing.map(\.id).filter { !shownIDs.contains($0) }
        settingsManager.setHomeRowOrder(shown + others, profileID: profileID)
    }

    func resetRowPreferences() {
        settingsManager.resetHomeRows(profileID: profileID)
    }

    var hasContent: Bool {
        rows.contains { $0.hub.hasItems }
    }

    // MARK: - Loading

    func load() async {
        guard refreshGate.startInitialLoadIfNeeded() else { return }
        await reload()
    }

    /// Reloads every server.
    func reload() async {
        await reload(servers: nil, preservingExistingContent: false)
    }

    /// Automatic refresh fully reloads the servers changed from the app or whose settings changed, and every server
    /// once the last full reload is old enough. Otherwise only the watching rows are refreshed, as progress can move
    /// on another device.
    func refreshIfNeeded(now: Date = Date()) async {
        guard !isPlaybackActive, refreshGate.hasStartedInitialLoad else { return }
        if libraryOrder != builtLibraryOrder {
            rebuild()
        } else {
            rebuildHero()
        }
        var reloaded = serversWithContentChanges.union(serversWithConfigurationChanges)
        let shownRowIDs = shownRowIDs
        if shownRowIDs != loadedShownRowIDs {
            let changed = shownRowIDs.symmetricDifference(loadedShownRowIDs)
            reloaded.formUnion(changed.compactMap(HomeRow.server(fromRowID:)))
            loadedShownRowIDs = shownRowIDs
        }
        let failed = registry.readyServers.subtracting(loadedServers)
        if !failed.isEmpty,
           lastFailedServersRetry.map({ now.timeIntervalSince($0) >= Self.failedServersRetryInterval }) ?? true
        {
            lastFailedServersRetry = now
            reloaded.formUnion(failed)
        }
        if !reloaded.isEmpty {
            await reload(servers: reloaded, preservingExistingContent: true)
        }

        let others = Set(registry.enabledSessions.map(\.identity)).subtracting(reloaded)
        guard !others.isEmpty else { return }
        if refreshGate.shouldRefresh(now: now, isLoading: isLoading) {
            await reload(servers: others, preservingExistingContent: true)
        } else {
            await refreshWatchingRows(servers: others.intersection(loadedServers))
        }
    }

    /// Requests made while a refresh runs join it. Servers it does not cover are fetched once it ends.
    private func refreshWatchingRows(servers: Set<ServerIdentity>) async {
        guard !servers.isEmpty else { return }
        if let running = watchingRowsTask {
            await running.task.value
            await refreshWatchingRows(servers: servers.subtracting(running.servers))
            return
        }
        let task = Task { [weak self] in
            guard let self else { return }
            await fetchWatchingRows(servers: servers)
            // Cleared before the task ends, so a request that joined it never finds it again.
            watchingRowsTask = nil
        }
        watchingRowsTask = (servers, task)
        await task.value
    }

    private func fetchWatchingRows(servers: Set<ServerIdentity>) async {
        let generation = rowsLoadGeneration
        let sessions = registry.sessions.filter { servers.contains($0.identity) }
        let watchStateRevisions = Dictionary(
            sessions.compactMap { session in
                registry.services(for: session.identity).map { (session.identity, $0.serverEventRevision.watchState) }
            },
            uniquingKeysWith: { first, _ in first },
        )
        let configurations = Dictionary(
            sessions.map { ($0.identity, loadConfiguration(for: $0.identity)) },
            uniquingKeysWith: { first, _ in first },
        )
        let result = await sessionManager.aggregation.fanOut(servers: sessions) { services in
            let configuration = configurations[services.identity]
            return try await services.home.loadWatchingRows(
                hiddenLibraryIDs: configuration?.hiddenLibraryIDs ?? [],
                mergesNextUp: configuration?.mergesNextUp ?? false,
            )
        }
        guard !Task.isCancelled, generation == rowsLoadGeneration else { return }
        for (server, watchingRows) in result.value {
            // A server removed from the home meanwhile stays out of it.
            guard let rows = rowsByServer[server], !cachedOnlyServers.contains(server) else { continue }
            rowsByServer[server] = watchingRows + rows.filter { !$0.isWatchingRow }
            if let revision = watchStateRevisions[server] {
                loadedServerEventRevisions[server]?.watchState = revision
            }
        }
        rebuild()
    }

    /// Runs while the home is on screen, for progress made on another device while the app stays in front.
    func refreshPeriodically() async {
        while true {
            do {
                try await Task.sleep(for: Self.periodicRefreshInterval)
            } catch {
                return
            }
            await refreshIfNeeded()
        }
    }

    /// Revision of what each server's home shows, to observe changes made anywhere in the app.
    var contentRevisions: [ServerIdentity: Int] {
        Dictionary(
            registry.connectedServices.map { ($0.identity, $0.homeContentRevision) },
            uniquingKeysWith: { first, _ in first },
        )
    }

    /// Reloads the servers whose content changed since their last load. Grouped, so marking several episodes in a
    /// row reloads once.
    func refreshAfterContentChanges() {
        contentRefreshTask?.cancel()
        contentRefreshTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(500))
            guard let self, !Task.isCancelled, !isPlaybackActive else { return }
            let changed = serversWithContentChanges
            guard !changed.isEmpty else { return }
            await reload(servers: changed, preservingExistingContent: true)
        }
    }

    /// Revision of the events each server reported, to reload for changes made outside the app.
    var serverEventRevisions: [ServerIdentity: ServerEventRevision] {
        Dictionary(
            registry.connectedServices.map { ($0.identity, $0.serverEventRevision) },
            uniquingKeysWith: { first, _ in first },
        )
    }

    /// A library scan reports every item it processes. Each server reloads at most once per interval and one load
    /// at a time, with a last one after its final event. A watch state change only refreshes the watching rows.
    func refreshAfterServerEvents(excluding excluded: Set<ServerIdentity> = []) {
        guard refreshGate.hasStartedInitialLoad else { return }
        for server in loadedServers.subtracting(excluded)
            where serverEventRefreshes[server] == nil && hasPendingServerEvents(server)
        {
            serverEventRefreshes[server] = Task { [weak self] in
                await self?.refreshAfterServerEvents(of: server)
                self?.serverEventRefreshes[server] = nil
            }
        }
    }

    private func refreshAfterServerEvents(of server: ServerIdentity) async {
        while !Task.isCancelled, !isPlaybackActive, loadedServers.contains(server),
              let revision = registry.services(for: server)?.serverEventRevision,
              let loaded = loadedServerEventRevisions[server], loaded != revision
        {
            if loaded.media != revision.media {
                await reload(servers: [server], preservingExistingContent: true)
            } else {
                await refreshWatchingRows(servers: [server])
            }
            // A failed load stays pending until the next event or load, instead of retrying an unreachable server.
            guard loadedServerEventRevisions[server] != loaded else { return }
            try? await Task.sleep(for: Self.serverEventRefreshInterval)
        }
    }

    private func hasPendingServerEvents(_ server: ServerIdentity) -> Bool {
        loadedServerEventRevisions[server] != registry.services(for: server)?.serverEventRevision
    }

    private var serversWithContentChanges: Set<ServerIdentity> {
        guard refreshGate.hasStartedInitialLoad else { return [] }
        return Set(contentRevisions.compactMap { server, revision in
            loadedServers.contains(server) && loadedContentRevisions[server] != revision ? server : nil
        })
    }

    private var serversWithConfigurationChanges: Set<ServerIdentity> {
        guard refreshGate.hasStartedInitialLoad else { return [] }
        return loadedServers.filter { loadedConfigurations[$0] != loadConfiguration(for: $0) }
    }

    private func loadConfiguration(for server: ServerIdentity) -> LoadConfiguration {
        let hidden = settingsManager.libraryPreferences(profileID: profileID).hiddenLibraries
        return LoadConfiguration(
            hiddenLibraryIDs: Set(hidden.filter { $0.server == server }.map(\.libraryID)),
            includesPlaylists: settingsManager.interface.displayPlaylists,
            mergesNextUp: settingsManager.interface.mergesNextUpIntoContinueWatching,
            loadsFeatured: settingsManager.interface.homeHero == .discover,
        )
    }

    private var libraryOrder: [LibraryIdentity] {
        settingsManager.libraryPreferences(profileID: profileID).libraryOrder
    }

    /// After playback, only the item's server is reloaded to update Reprendre and Next Up.
    func refresh(server: ServerIdentity) async {
        await reload(servers: [server], preservingExistingContent: true)
    }

    /// Merges servers that became ready since the last load and drops the rows of disabled servers, without reloading
    /// the others.
    func syncServers() async {
        let ready = registry.readyServers
        // A disabled server, or an unreachable one while others answer, leaves the home; its row preferences stay.
        let kept = ready.isEmpty ? Set(registry.enabledSessions.map(\.identity)) : ready
        let removed = Set(rowsByServer.keys).subtracting(kept)
        if !removed.isEmpty {
            for server in removed {
                rowsByServer[server] = nil
                catalogByServer[server] = nil
                featuredByServer[server] = nil
                cachedOnlyServers.remove(server)
            }
            loadedServers.subtract(removed)
            rebuild()
        }
        let arrived = ready.subtracting(loadedServers)
        guard refreshGate.hasStartedInitialLoad, !arrived.isEmpty else { return }
        await reload(servers: arrived, preservingExistingContent: true)
    }

    private func reload(servers: Set<ServerIdentity>?, preservingExistingContent: Bool) async {
        if servers == nil {
            loadTask?.cancel()
        }
        let task = Task { [weak self] in
            guard let self else { return }
            await fetch(servers: servers, preservingExistingContent: preservingExistingContent)
        }
        if servers == nil {
            loadTask = task
        }
        await task.value
    }

    private func fetch(servers: Set<ServerIdentity>?, preservingExistingContent: Bool) async {
        rowsLoadGeneration += 1
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }

        #if !os(tvOS)
            if availableRows.isEmpty {
                showCachedHome()
            }
        #endif

        let sessions = registry.sessions.filter { servers?.contains($0.identity) ?? true }
        let configurations = Dictionary(
            sessions.map { ($0.identity, loadConfiguration(for: $0.identity)) },
            uniquingKeysWith: { first, _ in first },
        )
        // Taken before the request, so a change made while it runs triggers another reload.
        var generations: [ServerIdentity: Int] = [:]
        var eventRevisions: [ServerIdentity: ServerEventRevision] = [:]
        for session in sessions {
            let services = registry.services(for: session.identity)
            loadedContentRevisions[session.identity] = services?.homeContentRevision
            eventRevisions[session.identity] = services?.serverEventRevision
            loadedConfigurations[session.identity] = configurations[session.identity]
            let generation = (serverLoadGenerations[session.identity] ?? 0) + 1
            serverLoadGenerations[session.identity] = generation
            generations[session.identity] = generation
        }
        let shownRowIDs = shownRowIDs
        loadedShownRowIDs = shownRowIDs
        let loadsFeatured = settingsManager.interface.homeHero == .discover
        async let featured = fetchFeatured(sessions: loadsFeatured ? sessions : [], configurations: configurations)
        let result = await sessionManager.aggregation.fanOut(servers: sessions) { services in
            let configuration = configurations[services.identity]
            return try await services.home.loadHome(
                hiddenLibraryIDs: configuration?.hiddenLibraryIDs ?? [],
                includesPlaylists: configuration?.includesPlaylists ?? false,
                shownRowIDs: shownRowIDs,
                mergesNextUp: configuration?.mergesNextUp ?? false,
            )
        }
        let featuredResult = await featured
        guard !Task.isCancelled else { return }

        let latest = Set(generations.filter { serverLoadGenerations[$0.key] == $0.value }.keys)
        for (server, content) in result.value where latest.contains(server) {
            rowsByServer[server] = content.rows
        }
        for (server, candidates) in featuredResult where latest.contains(server) {
            featuredByServer[server] = candidates
        }
        let succeeded = result.succeeded.intersection(latest)
        cachedOnlyServers.subtract(succeeded)
        loadedServers.formUnion(succeeded)
        // A failed or outdated load leaves its events pending.
        for server in succeeded {
            loadedServerEventRevisions[server] = eventRevisions[server]
        }
        if servers == nil, !result.succeeded.isEmpty {
            // Servers that did not answer are absent from the home; their row preferences are untouched.
            for server in Set(rowsByServer.keys).subtracting(result.succeeded) {
                rowsByServer[server] = nil
                featuredByServer[server] = nil
                cachedOnlyServers.remove(server)
            }
            loadedServers = result.succeeded
        }

        #if !os(tvOS)
            if registry.activeSessions.isEmpty {
                await loadOfflineHome()
            }
        #endif

        if loadsFeatured, servers == nil || !hasLoadedTrending {
            loadTrending()
        }
        rebuild()
        if !hasContent, !result.failed.isEmpty, result.succeeded.isEmpty, !preservingExistingContent {
            errorMessage = String(localized: "home.error.unavailable")
        }
        // Events can arrive during a server's first load, or while a newer load discarded watching rows.
        refreshAfterServerEvents(excluding: result.failed)
    }

    private func rebuild() {
        let names = Dictionary(
            registry.sessions.map { ($0.identity, $0.name) },
            uniquingKeysWith: { first, _ in first },
        )
        let order = registry.sessions.map(\.identity)
        let homes = order.compactMap { server -> HomeAggregation.ServerHome? in
            guard let rows = rowsByServer[server] else { return nil }
            return HomeAggregation.ServerHome(server: server, serverName: names[server] ?? server.id, rows: rows)
        }
        let libraryOrder = libraryOrder
        builtLibraryOrder = libraryOrder
        let rows = HomeAggregation.merge(
            homes,
            libraryOrder: libraryOrder,
            showsServerNames: showsServerNames,
            localPlaybackDate: localPlaybackDate(for: homes),
        )
        // An unchanged home is left as is, so a periodic refresh does not move the tvOS focus.
        if rows != availableRows {
            availableRows = rows
        }
        let catalogHomes = order.compactMap { server -> HomeAggregation.ServerHome? in
            let loaded = Set(rowsByServer[server]?.map(\.id) ?? [])
            let extra = (catalogByServer[server] ?? []).filter { !loaded.contains($0.id) }
            guard !extra.isEmpty else { return nil }
            return HomeAggregation.ServerHome(server: server, serverName: names[server] ?? server.id, rows: extra)
        }
        let catalogRows = HomeAggregation.merge(
            catalogHomes,
            libraryOrder: libraryOrder,
            showsServerNames: showsServerNames,
        )
        let editable = availableRows + catalogRows
        if editable != editableRows {
            editableRows = editable
        }
        let allCatalogRows = HomeAggregation.merge(
            order.compactMap { server in
                catalogByServer[server].map { HomeAggregation.ServerHome(server: server, serverName: "", rows: $0) }
            },
            libraryOrder: libraryOrder,
            showsServerNames: false,
        )
        var seenGroups = Set<String>()
        libraryGroupOrder = allCatalogRows.map(Self.groupID(of:)).filter { seenGroups.insert($0).inserted }
        rebuildHero()
    }

    // MARK: - Hero

    var heroSource: HomeHeroSource {
        settingsManager.interface.homeHero
    }

    /// Applies a change of the hero settings without waiting for the next refresh.
    func heroSettingsChanged() {
        rebuildHero()
        guard heroSource == .discover, refreshGate.hasStartedInitialLoad else { return }
        let missing = loadedServers.subtracting(featuredByServer.keys)
        if !missing.isEmpty {
            Task { await reload(servers: missing, preservingExistingContent: true) }
        } else if settingsManager.interface.homeHeroIncludesTrending, !hasLoadedTrending, !isTrendingPending {
            loadTrending()
        }
    }

    private func fetchFeatured(
        sessions: [ServerSession],
        configurations: [ServerIdentity: LoadConfiguration],
    ) async -> [ServerIdentity: [FeaturedCandidate]] {
        guard !sessions.isEmpty else { return [:] }
        return await sessionManager.aggregation.fanOut(servers: sessions) { services in
            try await services.home.loadFeaturedCandidates(
                hiddenLibraryIDs: configurations[services.identity]?.hiddenLibraryIDs ?? [],
            )
        }.value
    }

    /// Trending titles load after the home, as they take a search per title on every server.
    private func loadTrending() {
        trendingTask?.cancel()
        guard settingsManager.interface.homeHeroIncludesTrending, let seerrBaseURL else {
            isTrendingPending = false
            return
        }
        isTrendingPending = true
        let sessions = registry.sessions
        let hidden = settingsManager.libraryPreferences(profileID: profileID).hiddenLibraries
        let hiddenByServer = Dictionary(grouping: hidden, by: \.server).mapValues { Set($0.map(\.libraryID)) }
        let loader = FeaturedTrendingLoader(baseURL: seerrBaseURL, aggregation: sessionManager.aggregation)
        trendingTask = Task { [weak self] in
            let candidates = await loader.candidates(sessions: sessions, hiddenLibraryIDs: hiddenByServer)
            guard let self, !Task.isCancelled else { return }
            trendingCandidates = candidates
            isTrendingPending = false
            hasLoadedTrending = true
            rebuildHero()
        }
    }

    private func rebuildHero() {
        let slides: [HomeHeroSlide] = switch heroSource {
        case .off:
            []
        case .continueWatching:
            HomeHeroSlides.resume(from: availableRows)
        case .discover:
            HomeHeroSlides.featured(featuredSelection())
        }
        if slides != heroSlides {
            heroSlides = slides
        }
    }

    /// Today's titles: the saved selection keeps its places, and shows alone until the servers answer.
    private func featuredSelection() -> [FeaturedCandidate] {
        let seed = FeaturedSeed.make(profileID: profileID, date: now())
        let stored = settingsManager.featuredSelection(profileID: profileID).flatMap { $0.day == seed.day ? $0 : nil }
        let watching = HomeHeroSlides.watchingItems(in: availableRows)
        let order = registry.sessions.map(\.identity)
        guard !featuredByServer.isEmpty else {
            guard let stored else { return [] }
            let servers = order.map { server in
                ServerFeaturedCandidates(server: server, candidates: stored.candidates.filter { $0.server == server })
            }
            return FeaturedAggregation.select(
                servers,
                excluding: watching,
                previous: stored.candidates.map(\.id),
                seed: seed,
            )
        }
        let includesTrending = settingsManager.interface.homeHeroIncludesTrending
        let trending = Dictionary(grouping: includesTrending ? trendingCandidates : [], by: \.server)
        let servers = order.compactMap { server -> ServerFeaturedCandidates? in
            let candidates = (featuredByServer[server] ?? []) + (trending[server] ?? [])
            return candidates.isEmpty ? nil : ServerFeaturedCandidates(server: server, candidates: candidates)
        }
        let selection = FeaturedAggregation.select(
            servers,
            excluding: watching,
            previous: stored?.candidates.map(\.id) ?? [],
            seed: seed,
        )
        if !isTrendingPending, selection != stored?.candidates {
            settingsManager.setFeaturedSelection(
                FeaturedSelection(day: seed.day, candidates: selection),
                profileID: profileID,
            )
        }
        return selection
    }

    // MARK: - Catalog

    private var shownRowIDs: Set<String> {
        Set(settingsManager.homeRowPreferences(profileID: profileID).shownRowIDs)
    }

    /// Loads the rows the user can add to the home, for the settings.
    func loadCatalog() async {
        let hidden = settingsManager.libraryPreferences(profileID: profileID).hiddenLibraries
        let result = await sessionManager.aggregation.fanOut(servers: registry.sessions) { services in
            let hiddenIDs = Set(hidden.filter { $0.server == services.identity }.map(\.libraryID))
            return try await services.home.homeRowCatalog(hiddenLibraryIDs: hiddenIDs)
        }
        guard !Task.isCancelled else { return }
        for (server, rows) in result.value {
            catalogByServer[server] = rows
        }
        rebuild()
    }

    // MARK: - Offline

    /// Servers shown from their cache until they answer.
    @ObservationIgnored private var cachedOnlyServers: Set<ServerIdentity> = []

    #if !os(tvOS)
        /// The cached home of every server, shown immediately while the servers answer.
        private func showCachedHome() {
            for services in registry.connectedServices where rowsByServer[services.identity] == nil {
                guard let cached = (services.home as? CachedHomeService)?.cachedHome() else { continue }
                rowsByServer[services.identity] = cached.rows
                cachedOnlyServers.insert(services.identity)
            }
            rebuild()
        }

        /// Without any reachable server, each server's offline home (downloads and last cached rows) is aggregated.
        private func loadOfflineHome() async {
            for services in registry.connectedServices {
                let hidden = settingsManager.libraryPreferences(profileID: profileID).hiddenLibraries
                    .filter { $0.server == services.identity }.map(\.libraryID)
                guard let content = try? await services.home.loadHome(
                    hiddenLibraryIDs: Set(hidden),
                    includesPlaylists: settingsManager.interface.displayPlaylists,
                    shownRowIDs: shownRowIDs,
                    mergesNextUp: settingsManager.interface.mergesNextUpIntoContinueWatching,
                ) else { continue }
                rowsByServer[services.identity] = content.rows
                cachedOnlyServers.insert(services.identity)
            }
        }
    #endif

    private func localPlaybackDate(for homes: [HomeAggregation.ServerHome]) -> (MediaIdentity) -> Date? {
        #if os(tvOS)
            return { _ in nil }
        #else
            guard let store = OfflineCoordinator.shared.store else { return { _ in nil } }
            var dates: [MediaIdentity: Date] = [:]
            for home in homes {
                guard let owner = registry.services(for: home.server)?.owner else { continue }
                let ids = home.rows.filter { $0.kind != .hub }.flatMap(\.items).compactMap(\.playableItem?.id)
                for (id, state) in store.watchStates(itemIDs: ids, owner: owner, localOnly: true) {
                    if let date = state.lastViewedAt {
                        dates[MediaIdentity(server: home.server, itemID: id)] = date
                    }
                }
            }
            return { dates[$0] }
        #endif
    }
}

struct HomeRowGroup: Identifiable {
    let id: String
    let libraryName: String?
    let serverName: String?
    let isExcludedFromServerHome: Bool
    var rows: [HomeRow]
}
