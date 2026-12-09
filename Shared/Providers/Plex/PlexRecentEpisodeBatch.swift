import Foundation

/// New episodes behind the show and season cards of Plex's recently added TV rows. Plex groups recent episodes into
/// those cards without saying how many came, so the count is taken from the library's newest episodes: the episodes of
/// the card added within a day of its newest one.
enum PlexRecentEpisodeBatch {
    static let window: TimeInterval = 24 * 3600
    static let pageSize = 100

    /// Newest episodes of one library, newest first, with the sizes Plex reported for them.
    struct Page {
        let episodes: [PlexItem]
        /// Entries Plex sent; more than `episodes` when some could not be decoded.
        let size: Int?
        let totalSize: Int?
    }

    /// Libraries whose newest episodes are needed, in a stable order. A card whose library is unknown needs every
    /// library its row names, or every TV library when the row names none.
    static func sectionIDs(in rows: [HomeRow], tvSectionIDs: [String]) -> [String] {
        let ids = rows.filter(isRecentlyAddedTVRow).flatMap { row in
            let rowIDs = sectionIDs(of: row)
            return cards(in: row).flatMap { card in
                sectionID(of: card, in: row).map { [$0] } ?? (rowIDs.isEmpty ? tvSectionIDs : rowIDs)
            }
        }
        return Set(ids).filter { Int($0) != nil }.sorted()
    }

    /// Rows with the counts of the libraries that answered; a library without a page leaves its cards without count.
    /// A card whose library is unknown, in a row merging several libraries, is looked up in every page.
    static func applying(pages: [String: Page], to rows: [HomeRow]) -> [HomeRow] {
        rows.map { row in
            guard isRecentlyAddedTVRow(row) else { return row }
            var counted = row
            for card in cards(in: row) {
                let candidates = sectionID(of: card, in: row).map { [pages[$0]].compactMap(\.self) }
                    ?? pages.keys.sorted().compactMap { pages[$0] }
                if let count = candidates.lazy.compactMap({ count(for: card, in: $0) }).first {
                    counted.newEpisodeCounts[card.id] = count
                }
            }
            return counted
        }
    }

    /// Episodes of the card added within `window` of its newest one; `nil` below 2, or when the page may miss some.
    static func count(for card: MediaItem, in page: Page) -> Int? {
        let episodes = page.episodes.filter { episode in
            let parent = card.type == .season ? episode.parentRatingKey : episode.grandparentRatingKey
            return episode.type == .episode && parent == card.id
        }
        let addedDates = episodes.compactMap { $0.addedAt.map(TimeInterval.init) }
        guard addedDates.count == episodes.count, let newest = addedDates.max() else { return nil }
        let cutoff = newest - window
        guard isComplete(page, since: cutoff) else { return nil }
        // An episode of the batch without the key that ties it to the card could still belong to it. Without its
        // season it can only belong to a season card of its own show, or of an unknown one.
        let hasOrphans = page.episodes.contains { episode in
            guard episode.type == .episode, episode.addedAt.map({ TimeInterval($0) >= cutoff }) != false else {
                return false
            }
            guard card.type == .season else { return episode.grandparentRatingKey == nil }
            guard episode.parentRatingKey == nil else { return false }
            guard let show = episode.grandparentRatingKey, let cardShow = card.parentRatingKey else { return true }
            return show == cardShow
        }
        guard !hasOrphans else { return nil }
        let count = addedDates.count { $0 >= cutoff }
        return count >= 2 ? count : nil
    }

    /// The page holds every episode added since `cutoff`: nothing was lost in decoding, and either it lists the whole
    /// library or its oldest episode is older than the cutoff.
    private static func isComplete(_ page: Page, since cutoff: TimeInterval) -> Bool {
        guard page.size == page.episodes.count else { return false }
        if let totalSize = page.totalSize, totalSize <= page.episodes.count {
            return true
        }
        guard let oldest = page.episodes.compactMap(\.addedAt).min() else { return false }
        return TimeInterval(oldest) < cutoff
    }

    /// Recently added TV rows, per library or merged across libraries, whether promoted or turned on by the user.
    static func isRecentlyAddedTVRow(_ row: HomeRow) -> Bool {
        guard row.kind == .hub, row.hub.server?.provider == .plex else { return false }
        let id = row.hub.id.lowercased()
        let path = URLComponents(string: row.hub.key)?.path.lowercased() ?? ""
        let isRecentlyAdded = id.contains("recentlyadded") || id.hasPrefix("home.television.recent")
            || path.hasSuffix("/recentlyadded")
        return isRecentlyAdded && !cards(in: row).isEmpty
    }

    private static func cards(in row: HomeRow) -> [MediaItem] {
        row.items.compactMap(\.playableItem).filter { $0.type == .series || $0.type == .season }
    }

    /// The card's own library, or the row's when it names exactly one.
    private static func sectionID(of card: MediaItem, in row: HomeRow) -> String? {
        if let sectionID = card.librarySectionID {
            return sectionID
        }
        let rowIDs = sectionIDs(of: row)
        return rowIDs.count == 1 ? rowIDs.first : nil
    }

    /// Libraries a row names: `sectionID` or `contentDirectoryID` (a comma separated list on merged rows) in its key,
    /// or the section in its hub id.
    private static func sectionIDs(of row: HomeRow) -> [String] {
        let query = URLComponents(string: row.hub.key)?.queryItems ?? []
        let listed = query.filter { $0.name == "sectionID" || $0.name == "contentDirectoryID" }
            .flatMap { ($0.value ?? "").split(separator: ",").map { String($0).trimmingCharacters(in: .whitespaces) } }
            .filter { !$0.isEmpty }
        if !listed.isEmpty {
            return Array(Set(listed)).sorted()
        }
        return HomeRow.plexSectionID(fromHubID: row.hub.id).map { [$0] } ?? []
    }
}

/// Hands a single waiting caller the first value delivered, from whichever source comes first; later values are
/// dropped. A value delivered before the caller waits is handed over when it does.
final nonisolated class FirstResult<Value>: @unchecked Sendable {
    private let lock = NSLock()
    private var continuation: CheckedContinuation<Value, Never>?
    private var delivered: Value?
    private var isDone = false

    func wait(with continuation: CheckedContinuation<Value, Never>) {
        let value: Value? = lock.withLock {
            guard !isDone else { return delivered }
            self.continuation = continuation
            return nil
        }
        if let value {
            continuation.resume(returning: value)
        }
    }

    func deliver(_ value: Value) {
        let continuation: CheckedContinuation<Value, Never>? = lock.withLock {
            guard !isDone else { return nil }
            isDone = true
            delivered = value
            defer { self.continuation = nil }
            return self.continuation
        }
        continuation?.resume(returning: value)
    }
}
