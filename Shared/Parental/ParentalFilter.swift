import Foundation

/// Provider calls the parental filter needs.
@MainActor
protocol ParentalMetadataSource: AnyObject {
    /// Ratings known to the server with their age, as the server spells them.
    func ratingTable() async throws -> [String: Int]
    /// Records of movies and series, keyed by item id. Missing ids are unknown to the server.
    func records(for itemIDs: [String]) async throws -> [String: ParentalRecord]
    func libraryIDs() async throws -> [String]
}

/// Judges the items of one server for the active child profile. Records of series and movies are fetched in batches
/// and kept for the session.
@MainActor
final class ParentalFilter {
    let server: ServerIdentity
    let controls: ParentalControls
    private let source: any ParentalMetadataSource

    private var records: [String: ParentalRecord] = [:]
    private var unavailableRecords: Set<String> = []
    private var resolver: ContentRatingAgeResolver?
    private var libraryIDsTask: Task<[String], Error>?

    private static let batchSize = 50

    init(server: ServerIdentity, controls: ParentalControls, source: any ParentalMetadataSource) {
        self.server = server
        self.controls = controls
        self.source = source
    }

    var allowedLibraryIDs: Set<String>? {
        controls.allowedLibraryIDs(on: server)
    }

    func allows(_ library: Library) -> Bool {
        controls.allows(library.identity)
    }

    /// The server's libraries the profile may not open, for services that take a list of hidden libraries.
    func excludedLibraryIDs() async throws -> Set<String> {
        guard let allowed = allowedLibraryIDs else { return [] }
        let task = libraryIDsTask ?? Task { try await source.libraryIDs() }
        libraryIDsTask = task
        do {
            return try await Set(task.value).subtracting(allowed)
        } catch {
            libraryIDsTask = nil
            throw error
        }
    }

    func ratingResolver() async -> ContentRatingAgeResolver {
        if let resolver {
            return resolver
        }
        let table: [String: Int]
        do {
            table = try await source.ratingTable()
        } catch {
            if !error.isCancellation {
                ErrorReporter.capture(error)
            }
            table = [:]
        }
        let resolved = ContentRatingAgeResolver(serverRatings: table)
        resolver = resolved
        return resolved
    }

    // MARK: - Verdicts

    func verdict(for item: MediaItem, libraryID: String? = nil) async -> ParentalVerdict {
        await verdicts(for: [item], libraryID: libraryID)[item.id] ?? .blocked(.unrated)
    }

    func allowed(_ items: [MediaItem], libraryID: String? = nil) async -> [MediaItem] {
        let verdicts = await verdicts(for: items, libraryID: libraryID)
        return items.filter { verdicts[$0.id]?.isAllowed == true }
    }

    func allowed(_ items: [MediaDisplayItem], libraryID: String? = nil) async -> [MediaDisplayItem] {
        let media = items.compactMap(\.playableItem)
        let verdicts = await verdicts(for: media, libraryID: libraryID)
        return items.filter { item in
            guard let media = item.playableItem else { return true }
            return verdicts[media.id]?.isAllowed == true
        }
    }

    func allowed(_ hubs: [Hub], libraryID: String? = nil) async -> [Hub] {
        var result: [Hub] = []
        for hub in hubs {
            let items = await allowed(hub.items, libraryID: libraryID)
            guard !items.isEmpty else { continue }
            result.append(hub.replacingItems(items))
        }
        return result
    }

    func allowed(_ rows: [HomeRow]) async -> [HomeRow] {
        var result: [HomeRow] = []
        for row in rows {
            let items = await allowed(row.items)
            guard !items.isEmpty else { continue }
            var filtered = row.replacingItems(items)
            filtered.copies = filtered.copies.filter { identity, _ in
                items.contains { $0.playableItem?.identity == identity }
            }
            result.append(filtered)
        }
        return result
    }

    func allowed(_ page: MediaPage<MediaDisplayItem>, libraryID: String? = nil) async -> MediaPage<MediaDisplayItem> {
        await MediaPage(
            items: allowed(page.items, libraryID: libraryID),
            startIndex: page.startIndex,
            totalCount: page.totalCount,
        )
    }

    func verdicts(for items: [MediaItem], libraryID: String? = nil) async -> [String: ParentalVerdict] {
        let judged = items.filter { !$0.isParentalContainer }
        await loadRecords(for: judged, libraryID: libraryID)
        let resolver = await ratingResolver()
        var verdicts: [String: ParentalVerdict] = [:]
        for item in items {
            guard !item.isParentalContainer else {
                verdicts[item.id] = .allowed
                continue
            }
            verdicts[item.id] = ParentalRules.verdict(
                for: subject(for: item, libraryID: libraryID),
                controls: controls,
                resolver: resolver,
            )
        }
        return verdicts
    }

    // MARK: - Records

    func subject(for item: MediaItem, libraryID: String?) -> ParentalSubject {
        let recordID = item.parentalRootID ?? item.id
        let root: ParentalSubject.Root = if let record = records[recordID] {
            .resolved(record)
        } else if item.parentalRootID != nil, unavailableRecords.contains(recordID) {
            .unavailable
        } else {
            .itself
        }
        return ParentalSubject(
            server: server,
            libraryID: libraryID ?? item.librarySectionID,
            rating: item.contentRating,
            ratingAge: nil,
            root: root,
        )
    }

    private func loadRecords(for items: [MediaItem], libraryID: String?) async {
        let resolver = await ratingResolver()
        var needed: [String] = []
        for item in items {
            let recordID = item.parentalRootID ?? item.id
            guard records[recordID] == nil, !unavailableRecords.contains(recordID), !needed.contains(recordID) else {
                continue
            }
            if needsRecord(item, libraryID: libraryID, resolver: resolver) {
                needed.append(recordID)
            }
        }
        for start in stride(from: 0, to: needed.count, by: Self.batchSize) {
            let batch = Array(needed[start ..< min(start + Self.batchSize, needed.count)])
            do {
                let loaded = try await source.records(for: batch)
                records.merge(loaded) { _, new in new }
                unavailableRecords.formUnion(Set(batch).subtracting(loaded.keys))
            } catch {
                guard !error.isCancellation else { return }
                if !error.isTransportFailure {
                    ErrorReporter.capture(error)
                }
                unavailableRecords.formUnion(batch)
            }
        }
    }

    private func needsRecord(_ item: MediaItem, libraryID: String?, resolver: ContentRatingAgeResolver) -> Bool {
        if controls.libraries != .all, (libraryID ?? item.librarySectionID) == nil {
            return true
        }
        guard controls.maxAge != nil else { return false }
        if item.parentalRootID != nil {
            return true
        }
        if case .age = resolver.resolve(item.contentRating) {
            return false
        }
        return true
    }
}

extension Hub {
    func replacingItems(_ items: [MediaDisplayItem]) -> Hub {
        Hub(id: id, key: key, hubKey: hubKey, title: title, size: items.count, more: more, items: items, server: server)
    }
}

extension HomeRow {
    func replacingItems(_ items: [MediaDisplayItem]) -> HomeRow {
        var row = HomeRow(
            id: id,
            kind: kind,
            style: style,
            hub: hub.replacingItems(items),
            serverName: serverName,
            libraryName: libraryName,
            isExcludedFromServerHome: isExcludedFromServerHome,
        )
        row.copies = copies
        return row
    }
}
