@testable import Strimr
import Testing

struct PlayerTrackTests {
    private func track(
        id: Int,
        type: PlayerTrack.TrackType = .subtitle,
        title: String? = nil,
        language: String? = "fre",
        codec: String? = "subrip",
        isForced: Bool = false,
        isExternal: Bool = false,
    ) -> PlayerTrack {
        PlayerTrack(
            id: id,
            ffIndex: id,
            providerStreamID: nil,
            type: type,
            title: title,
            language: language,
            codec: codec,
            isDefault: false,
            isForced: isForced,
            isHearingImpaired: false,
            isCommentary: false,
            isExternal: isExternal,
            isSelected: false,
        )
    }

    @Test func `matches the same language and flags in another file`() {
        let picked = track(id: 3, title: "Full")
        let nextFile = [
            track(id: 1, language: "eng"),
            track(id: 2, title: "Forced", isForced: true),
            track(id: 5, title: "Full"),
        ]

        #expect(picked.bestMatch(in: nextFile)?.id == 5)
    }

    @Test func `prefers the closest title and codec`() {
        let picked = track(id: 2, title: "SDH", codec: "ass")
        let nextFile = [
            track(id: 7, codec: "subrip"),
            track(id: 8, codec: "ass"),
            track(id: 9, title: "SDH", codec: "ass"),
        ]

        #expect(picked.bestMatch(in: nextFile)?.id == 9)
    }

    @Test func `finds nothing without the same language`() {
        let picked = track(id: 1, type: .audio, language: "jpn")
        let nextFile = [track(id: 1, type: .audio, language: "eng"), track(id: 2, language: "jpn")]

        #expect(picked.bestMatch(in: nextFile) == nil)
    }
}
