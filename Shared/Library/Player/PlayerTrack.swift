import Foundation

struct PlayerTrack: Identifiable, Hashable {
    enum TrackType: String {
        case audio
        case subtitle = "sub"
        case video
    }

    let id: Int
    let ffIndex: Int?
    let providerStreamID: Int?
    let type: TrackType
    let title: String?
    let language: String?
    let codec: String?
    let isDefault: Bool
    let isForced: Bool
    let isHearingImpaired: Bool
    let isCommentary: Bool
    let isExternal: Bool
    let isSelected: Bool

    var displayName: String {
        if let title, !title.isEmpty {
            return title
        }

        if let language, !language.isEmpty {
            return language.uppercased()
        }

        if let codec, !codec.isEmpty {
            return codec.uppercased()
        }

        return "Track \(id)"
    }
}

extension PlayerTrack {
    /// The track of another file that stands for this one: same kind, language and flags, then the closest title,
    /// codec and origin.
    func bestMatch(in tracks: [PlayerTrack]) -> PlayerTrack? {
        let candidates = tracks.filter { track in
            track.type == type
                && track.language == language
                && track.isForced == isForced
                && track.isHearingImpaired == isHearingImpaired
                && track.isCommentary == isCommentary
        }
        return candidates.max { similarity(to: $0) < similarity(to: $1) }
    }

    private func similarity(to track: PlayerTrack) -> Int {
        (track.title == title ? 4 : 0) + (track.codec == codec ? 2 : 0) + (track.isExternal == isExternal ? 1 : 0)
    }
}
