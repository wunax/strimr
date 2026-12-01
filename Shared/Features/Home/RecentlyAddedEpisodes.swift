import Foundation

/// Applies the user's presentation preferences only to provider rows containing recently added TV episodes.
@MainActor
enum RecentlyAddedEpisodes {
    static func displayRow(
        _ row: HomeRow,
        combinesEpisodes: Bool,
        hidesWatchedEpisodes: Bool,
    ) -> HomeRow? {
        guard row.kind == .hub else { return row }
        guard let hub = displayHub(
            row.hub,
            combinesEpisodes: combinesEpisodes,
            hidesWatchedEpisodes: hidesWatchedEpisodes,
        ) else { return nil }

        return HomeRow(
            id: row.id,
            kind: row.kind,
            style: row.style,
            hub: hub,
            serverName: row.serverName,
            libraryName: row.libraryName,
            isExcludedFromServerHome: row.isExcludedFromServerHome,
            copies: row.copies,
        )
    }

    /// Applies the same presentation to a Recently Added hub inside an individual TV library.
    static func displayHub(
        _ hub: Hub,
        combinesEpisodes: Bool,
        hidesWatchedEpisodes: Bool,
    ) -> Hub? {
        guard isRecentlyAdded(hub), hub.items.contains(where: isEpisode) else { return hub }

        let visible = hidesWatchedEpisodes
            ? hub.items.filter { !$0.isEpisode || !$0.isFullyWatched }
            : hub.items
        let items = combinesEpisodes ? combined(visible) : visible
        guard !items.isEmpty || hub.hasMoreItems else { return nil }

        return Hub(
            id: hub.id,
            key: hub.key,
            hubKey: hub.hubKey,
            title: hub.title,
            size: items.count,
            more: hub.more,
            items: items,
            server: hub.server,
        )
    }

    private static func isRecentlyAdded(_ hub: Hub) -> Bool {
        let identity = [hub.id, hub.key, hub.hubKey ?? ""]
            .joined(separator: " ")
            .lowercased()
        return identity.contains("recentlyadded") || hub.id.hasPrefix("jellyfin.latest.")
    }

    private static func isEpisode(_ item: MediaDisplayItem) -> Bool {
        item.playableItem?.type == .episode
    }

    private static func combined(_ items: [MediaDisplayItem]) -> [MediaDisplayItem] {
        var result: [MediaDisplayItem] = []
        var groupIndex: [SeriesIdentity: Int] = [:]
        var episodesBySeries: [SeriesIdentity: [MediaItem]] = [:]

        for item in items {
            guard let episode = item.playableItem,
                  episode.type == .episode,
                  let seriesID = episode.grandparentRatingKey,
                  episode.grandparentTitle != nil
            else {
                result.append(item)
                continue
            }
            let identity = SeriesIdentity(server: episode.identity.server, id: seriesID)
            if groupIndex[identity] == nil {
                groupIndex[identity] = result.count
                result.append(item) // Replaced after all episodes in the group are counted.
            }
            episodesBySeries[identity, default: []].append(episode)
        }

        for (identity, episodes) in episodesBySeries {
            guard episodes.count > 1,
                  let index = groupIndex[identity],
                  let latest = episodes.first
            else { continue }
            result[index] = .playable(seriesSummary(from: latest, episodes: episodes))
        }
        return result
    }

    private static func seriesSummary(from episode: MediaItem, episodes: [MediaItem]) -> MediaItem {
        let unwatched = episodes.count { !$0.isFullyWatched }
        return MediaItem(
            id: episode.grandparentRatingKey!,
            identity: MediaIdentity(server: episode.identity.server, itemID: episode.grandparentRatingKey!),
            guid: "\(episode.provider.rawValue)://series/\(episode.grandparentRatingKey!)",
            summary: nil,
            title: episode.grandparentTitle!,
            type: .series,
            parentRatingKey: nil,
            grandparentRatingKey: nil,
            genres: [],
            year: nil,
            duration: nil,
            videoResolution: nil,
            rating: nil,
            ratings: [],
            contentRating: nil,
            studio: nil,
            tagline: nil,
            // Never promote episode artwork to a series card: doing so bypasses episode spoiler protection.
            thumbPath: episode.grandparentThumbPath ?? episode.parentThumbPath,
            artPath: episode.grandparentArtPath ?? episode.artPath,
            artworkCornerColors: episode.artworkCornerColors,
            viewOffset: nil,
            viewCount: unwatched == 0 ? 1 : 0,
            childCount: nil,
            leafCount: episodes.count,
            viewedLeafCount: episodes.count - unwatched,
            watchState: MediaWatchState(
                isPlayed: unwatched == 0,
                playCount: unwatched == 0 ? 1 : 0,
                resumePosition: nil,
                unplayedItemCount: unwatched,
                isFavorite: false,
            ),
            grandparentTitle: nil,
            parentTitle: nil,
            parentIndex: nil,
            index: nil,
            grandparentThumbPath: nil,
            grandparentArtPath: nil,
            parentThumbPath: nil,
            librarySectionID: episode.librarySectionID,
            librarySectionTitle: episode.librarySectionTitle,
            externalIDs: episode.externalIDs,
            themePath: episode.themePath,
            logoPath: episode.grandparentLogoPath,
            recentlyAddedEpisodeCount: episodes.count,
        )
    }

    private struct SeriesIdentity: Hashable {
        let server: ServerIdentity
        let id: String
    }
}

private extension MediaDisplayItem {
    var isEpisode: Bool {
        playableItem?.type == .episode
    }
}
