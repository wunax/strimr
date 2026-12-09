import Foundation

/// New episodes behind the show and season cards of Plex's recently added TV rows. Plex groups recent episodes into
/// those cards without saying how many came, so the count is taken from the library's newest episodes: the episodes of
/// the card added within a day of its newest one.
enum PlexRecentEpisodeBatch {
    static let window: TimeInterval = 24 * 3600
    static let pageSize = 100

    /// Newest episodes of one library, newest first.
    struct Page {
        let episodes: [PlexItem]
        let totalSize: Int?
    }

    /// Libraries whose newest episodes are needed, in a stable order.
    static func sectionIDs(in rows: [HomeRow]) -> [String] {
        let ids = rows.filter(isRecentlyAddedTVRow).flatMap { row in
            cards(in: row).compactMap { sectionID(of: $0, in: row) }
        }
        return Set(ids).filter { Int($0) != nil }.sorted()
    }

    /// Rows with the counts of the libraries that answered; a library without a page leaves its cards without count.
    static func applying(pages: [String: Page], to rows: [HomeRow]) -> [HomeRow] {
        rows.map { row in
            guard isRecentlyAddedTVRow(row) else { return row }
            var counted = row
            for card in cards(in: row) {
                guard let sectionID = sectionID(of: card, in: row), let page = pages[sectionID],
                      let count = count(for: card, in: page)
                else { continue }
                counted.newEpisodeCounts[card.id] = count
            }
            return counted
        }
    }

    /// Episodes of the card added within `window` of its newest one; `nil` below 2, or when the page may have cut the
    /// batch off.
    static func count(for card: MediaItem, in page: Page) -> Int? {
        let addedDates = page.episodes.compactMap { episode -> Int? in
            guard episode.type == .episode, let addedAt = episode.addedAt else { return nil }
            let parent = card.type == .season ? episode.parentRatingKey : episode.grandparentRatingKey
            return parent == card.id ? addedAt : nil
        }
        guard let newest = addedDates.max() else { return nil }
        let cutoff = newest - Int(window)
        guard isComplete(page, since: cutoff) else { return nil }
        let count = addedDates.count { $0 >= cutoff }
        return count >= 2 ? count : nil
    }

    /// The page holds every episode added since `cutoff`: either it lists the whole library, or its oldest episode is
    /// older than the cutoff.
    private static func isComplete(_ page: Page, since cutoff: Int) -> Bool {
        let isWholeLibrary = page.totalSize.map { $0 <= page.episodes.count } ?? (page.episodes.count < pageSize)
        if isWholeLibrary {
            return true
        }
        guard let oldest = page.episodes.compactMap(\.addedAt).min() else { return false }
        return oldest < cutoff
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

    /// The card's own library, or the row's when the card does not carry one.
    private static func sectionID(of card: MediaItem, in row: HomeRow) -> String? {
        card.librarySectionID
            ?? URLComponents(string: row.hub.key)?.queryItems?.first { $0.name == "sectionID" }?.value
            ?? HomeRow.plexSectionID(fromHubID: row.hub.id)
    }
}
