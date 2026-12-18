import Foundation
@testable import Strimr
import Testing

@MainActor
struct ThemeMusicPlayerTests {
    private let server = ServerIdentity(provider: .plex, id: "server-a")
    private let url = URL(string: "https://example.com/theme")!

    @Test func `a show and its episodes share the same theme`() {
        let show = ThemeMusic(path: "/library/metadata/100/theme/1700000000", url: url, server: server)
        let episode = ThemeMusic(path: "/library/metadata/100/theme/1600000000", url: url, server: server)

        #expect(show.key == episode.key)
    }

    @Test func `different shows or servers do not share a theme`() {
        let show = ThemeMusic(path: "/library/metadata/100/theme/1700000000", url: url, server: server)
        let otherShow = ThemeMusic(path: "/library/metadata/200/theme/1700000000", url: url, server: server)
        let otherServer = ThemeMusic(
            path: "/library/metadata/100/theme/1700000000",
            url: url,
            server: ServerIdentity(provider: .plex, id: "server-b"),
        )

        #expect(show.key != otherShow.key)
        #expect(show.key != otherServer.key)
    }

    @Test func `paths without a version suffix are kept as is`() {
        #expect(ThemeMusic.stablePath("/library/metadata/100/theme") == "/library/metadata/100/theme")
        #expect(ThemeMusic.stablePath("/library/metadata/100/theme/abc") == "/library/metadata/100/theme/abc")
    }

    @Test func `a theme requested while a player is open does not play`() {
        let outputs = FakeThemeOutputs()
        let player = ThemeMusicPlayer(makePlayer: outputs.make)

        player.beginPlayback(UUID())
        player.request(theme(show: 100), owner: UUID(), volume: 0.5)

        #expect(outputs.created.isEmpty)
    }

    @Test func `opening a player stops the theme and the one still fading out`() {
        let outputs = FakeThemeOutputs()
        let player = ThemeMusicPlayer(makePlayer: outputs.make)
        let owner = UUID()
        player.request(theme(show: 100), owner: owner, volume: 0.5)
        player.request(theme(show: 200), owner: owner, volume: 0.5)
        #expect(outputs.playing.count == 2)

        player.beginPlayback(UUID())

        #expect(outputs.playing.isEmpty)
    }

    @Test func `a theme looked up while playback started does not play`() {
        let outputs = FakeThemeOutputs()
        let player = ThemeMusicPlayer(makePlayer: outputs.make)
        let owner = UUID()
        let generation = player.generation
        player.request(nil, owner: owner, volume: 0.5)

        // Play is tapped while the page still looks up its theme.
        player.silence()
        player.requestLookup(theme(show: 100), owner: owner, volume: 0.5, generation: generation)

        #expect(outputs.created.isEmpty)
    }

    @Test func `a theme looked up while a player was open does not play after it closes`() {
        let outputs = FakeThemeOutputs()
        let player = ThemeMusicPlayer(makePlayer: outputs.make)
        let owner = UUID()
        let playback = UUID()
        player.request(nil, owner: owner, volume: 0.5)
        player.beginPlayback(playback)
        let generation = player.generation
        player.request(nil, owner: owner, volume: 0.5)

        player.endPlayback(playback)
        player.requestLookup(theme(show: 100), owner: owner, volume: 0.5, generation: generation)

        #expect(outputs.created.isEmpty)
    }

    @Test func `a theme looked up by a page another page replaced does not play`() {
        let outputs = FakeThemeOutputs()
        let player = ThemeMusicPlayer(makePlayer: outputs.make)
        let previousPage = UUID()
        let generation = player.generation
        player.request(nil, owner: previousPage, volume: 0.5)
        player.request(theme(show: 200), owner: UUID(), volume: 0.5)

        player.requestLookup(theme(show: 100), owner: previousPage, volume: 0.5, generation: generation)

        #expect(outputs.created.count == 1)
    }

    @Test func `a theme looked up without interruption plays`() {
        let outputs = FakeThemeOutputs()
        let player = ThemeMusicPlayer(makePlayer: outputs.make)
        let owner = UUID()
        let generation = player.generation
        player.request(nil, owner: owner, volume: 0.5)

        player.requestLookup(theme(show: 100), owner: owner, volume: 0.5, generation: generation)

        #expect(outputs.playing.count == 1)
    }

    @Test func `theme music stays off until every open player has closed`() {
        let outputs = FakeThemeOutputs()
        let player = ThemeMusicPlayer(makePlayer: outputs.make)
        let first = UUID()
        let second = UUID()
        player.beginPlayback(first)
        player.beginPlayback(second)
        player.endPlayback(first)

        player.request(theme(show: 100), owner: UUID(), volume: 0.5)
        #expect(outputs.created.isEmpty)

        player.endPlayback(second)
        player.request(theme(show: 100), owner: UUID(), volume: 0.5)
        #expect(outputs.playing.count == 1)
    }

    @Test func `a theme looked up before theme music was turned off does not play`() {
        let outputs = FakeThemeOutputs()
        let player = ThemeMusicPlayer(makePlayer: outputs.make)
        let owner = UUID()
        let generation = player.generation
        player.request(nil, owner: owner, volume: 0.5)

        player.request(nil, owner: UUID(), volume: 0)
        player.requestLookup(theme(show: 100), owner: owner, volume: 0.5, generation: generation)

        #expect(outputs.created.isEmpty)
    }

    @Test func `after a player closes the silenced theme stays off and a new one plays`() {
        let outputs = FakeThemeOutputs()
        let player = ThemeMusicPlayer(makePlayer: outputs.make)
        let playback = UUID()
        player.request(theme(show: 100), owner: UUID(), volume: 0.5)
        player.beginPlayback(playback)
        player.endPlayback(playback)

        player.request(theme(show: 100), owner: UUID(), volume: 0.5)
        #expect(outputs.playing.isEmpty)

        player.request(theme(show: 200), owner: UUID(), volume: 0.5)
        #expect(outputs.playing.count == 1)
    }

    @Test func `turning theme music off while a player is open plays the theme again once turned back on`() {
        let outputs = FakeThemeOutputs()
        let player = ThemeMusicPlayer(makePlayer: outputs.make)
        let owner = UUID()
        let playback = UUID()
        player.request(theme(show: 100), owner: owner, volume: 0.5)
        player.beginPlayback(playback)

        player.request(theme(show: 100), owner: owner, volume: 0)
        player.endPlayback(playback)
        player.request(theme(show: 100), owner: owner, volume: 0.5)

        #expect(outputs.playing.count == 1)
    }

    private func theme(show: Int) -> ThemeMusic {
        ThemeMusic(path: "/library/metadata/\(show)/theme/1700000000", url: url, server: server)
    }
}

@MainActor
private final class FakeThemeOutputs {
    private(set) var created: [FakeThemeOutput] = []

    var playing: [FakeThemeOutput] {
        created.filter(\.isPlaying)
    }

    func make(_: URL) -> any ThemeMusicOutput {
        let output = FakeThemeOutput()
        created.append(output)
        return output
    }
}

@MainActor
private final class FakeThemeOutput: ThemeMusicOutput {
    var volume: Float = 0
    private(set) var isPlaying = false

    func play() {
        isPlaying = true
    }

    func pause() {
        isPlaying = false
    }
}
