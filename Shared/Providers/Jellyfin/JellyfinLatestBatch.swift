import Foundation

/// New episodes behind the cards of a "Latest" row. `Items/Latest` groups episodes added close together into their
/// series (or season, on newer servers) and sets the container's `ChildCount` to the number of grouped episodes, which
/// Jellyfin's own clients show as a badge. Folders only appear in that list as such groups.
enum JellyfinLatestBatch {
    static func counts(_ items: [JellyfinItem]) -> [String: Int] {
        items.reduce(into: [:]) { counts, item in
            guard item.kind == .series || item.kind == .season, let count = item.childCount, count >= 2 else { return }
            counts[item.id] = count
        }
    }
}
