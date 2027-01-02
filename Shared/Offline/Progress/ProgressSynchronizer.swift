import Foundation

/// Replays the offline progress journal of the active owner once their server is reachable again.
/// Conflicts are resolved with "most recent wins": local state is pushed only when its event is more recent than
/// the server's last viewed date (or the server never saw the item); otherwise the server state replaces it.
@MainActor
final class ProgressSynchronizer {
    private let store: OfflineStore
    private var runningOwners: Set<MediaOwner> = []

    init(store: OfflineStore) {
        self.store = store
    }

    /// Returns `true` when every pending entry was synchronized.
    @discardableResult
    func synchronize(owner: MediaOwner, services: MediaServices) async -> Bool {
        guard runningOwners.insert(owner).inserted else { return false }
        defer { runningOwners.remove(owner) }

        let pending = store.pendingJournal(owner: owner)
        guard !pending.isEmpty else { return true }
        var allSynced = true
        var syncedItemIDs: Set<String> = []
        for (itemID, entries) in Dictionary(grouping: pending, by: \.itemID) {
            guard !Task.isCancelled else { return false }
            let synced = await synchronize(itemID: itemID, entries: entries, owner: owner, services: services)
            allSynced = allSynced && synced
            if synced {
                syncedItemIDs.insert(itemID)
            }
        }
        services.noteWatchStateChanged()
        // A page that reloaded on reconnection still shows the local progress from before the sync.
        if !syncedItemIDs.isEmpty {
            services.apply(.watchStateChanged(itemIDs: syncedItemIDs))
        }
        return allSynced
    }

    private func synchronize(
        itemID: String,
        entries: [ProgressJournalRecord],
        owner: MediaOwner,
        services: MediaServices,
    ) async -> Bool {
        let ids = entries.compactMap(\.id)
        let ordered = entries.sorted { $0.occurredAt < $1.occurredAt }
        guard let latest = ordered.last else { return true }
        let lastWatched = ordered.last { $0.event == ProgressJournalEvent.watched.rawValue }
        let lastPosition = ordered.last {
            $0.event != ProgressJournalEvent.watched.rawValue && $0.position > 0
        }

        // The server state to keep when it cannot be read again, `nil` once local progress was pushed.
        var knownServerState: ServerItemWatchState?
        do {
            let server = try await services.playback.serverWatchState(itemID: itemID)
            let serverDate = server.lastViewedAt

            if let serverDate, latest.occurredAt <= serverDate {
                // The server saw more recent activity: it wins, unless a local "watched" is newer than it.
                if let lastWatched, lastWatched.occurredAt > serverDate, !server.isPlayed {
                    try await services.playback.markItemWatched(itemID: itemID, at: lastWatched.occurredAt)
                    TrackerCoordinator.shared.noteWatched(
                        itemID: itemID,
                        at: lastWatched.occurredAt,
                        detail: services.detail,
                    )
                } else {
                    knownServerState = server
                }
            } else {
                if let lastWatched {
                    try await services.playback.markItemWatched(itemID: itemID, at: lastWatched.occurredAt)
                    TrackerCoordinator.shared.noteWatched(
                        itemID: itemID,
                        at: lastWatched.occurredAt,
                        detail: services.detail,
                    )
                }
                // A rewatch started after the local "watched" still needs its position.
                if let lastPosition, lastWatched.map({ lastPosition.occurredAt > $0.occurredAt }) ?? true {
                    try await services.playback.pushItemPosition(
                        itemID: itemID,
                        position: lastPosition.position,
                        duration: lastPosition.duration,
                        at: lastPosition.occurredAt,
                    )
                }
            }

            store.markJournalSynced(ids: ids)
        } catch {
            return handle(error, ids: ids)
        }

        do {
            knownServerState = try await services.playback.serverWatchState(itemID: itemID)
        } catch {
            if !error.isCancellation, !error.isTransportFailure {
                ErrorReporter.capture(error)
            }
        }
        settleWatchState(itemID: itemID, owner: owner, syncedUntil: latest.occurredAt, server: knownServerState)
        return true
    }

    /// Local progress wins over every server payload while it is marked local, so a synchronized item must not stay so.
    private func settleWatchState(
        itemID: String,
        owner: MediaOwner,
        syncedUntil: Date,
        server: ServerItemWatchState?,
    ) {
        let local = store.watchState(itemID: itemID, owner: owner)
        // Played again during the sync: that progress is newer than `server`, and stays local until it is pushed too.
        let isPlayedSince = local?.lastViewedAt.map { $0 > syncedUntil } ?? false
        if isPlayedSince, store.pendingJournal(owner: owner).contains(where: { $0.itemID == itemID }) {
            return
        }
        if let server, !isPlayedSince {
            store.setWatchState(
                OfflineWatchState(
                    viewOffset: server.viewOffset,
                    viewCount: server.viewCount,
                    played: server.isPlayed,
                    lastViewedAt: server.lastViewedAt,
                    source: .server,
                ),
                itemID: itemID,
                owner: owner,
            )
        } else if var local {
            local.source = .server
            store.setWatchState(local, itemID: itemID, owner: owner)
        }
    }

    private func handle(_ error: Error, ids: [Int64]) -> Bool {
        guard !Task.isCancelled, !error.isCancellation else { return false }
        if error.isNotFound {
            // The item was deleted on the server: nothing left to synchronize it with.
            store.markJournalSynced(ids: ids)
            return true
        }
        store.markJournalFailed(ids: ids, error: String(describing: type(of: error)))
        if !error.isTransportFailure {
            ErrorReporter.capture(error)
        }
        return false
    }
}
