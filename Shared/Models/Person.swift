import Foundation

struct Person: Identifiable, Hashable, Codable {
    let id: String
    let name: String
    let thumbPath: String?
    /// The same person on plex.tv, which knows more about them than a Plex server does.
    let cloudID: String?
    /// Who the person is, when the server itself knows.
    let details: PersonDetails?

    init(
        id: String,
        name: String,
        thumbPath: String?,
        cloudID: String? = nil,
        details: PersonDetails? = nil,
    ) {
        self.id = id
        self.name = name
        self.thumbPath = thumbPath
        self.cloudID = cloudID
        self.details = details
    }

    init(directory: PlexPersonDirectory) {
        self.init(
            id: String(directory.id),
            name: directory.tag,
            thumbPath: directory.thumb,
            cloudID: directory.tagKey,
        )
    }
}
