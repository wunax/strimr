import AVFoundation
import SwiftUI

struct ThemeMusic: Equatable {
    let key: String
    let url: URL

    init(path: String, url: URL, server: ServerIdentity) {
        key = "\(server.provider.rawValue)|\(server.id)|\(Self.stablePath(path))"
        self.url = url
    }

    /// Plex suffixes theme paths with a timestamp that differs between a show and its episodes
    /// (`/library/metadata/1/theme/123`), so the suffix is dropped to keep one theme playing across them.
    static func stablePath(_ path: String) -> String {
        let components = path.split(separator: "/", omittingEmptySubsequences: false)
        guard components.count >= 2,
              components[components.count - 2] == "theme",
              let last = components.last, !last.isEmpty, last.allSatisfy(\.isNumber)
        else { return path }
        return components.dropLast().joined(separator: "/")
    }
}

/// The audio the theme music plays through, an `AVPlayer` outside of tests.
@MainActor
protocol ThemeMusicOutput: AnyObject {
    var volume: Float { get set }
    func play()
    func pause()
}

extension AVPlayer: ThemeMusicOutput {}

/// Plays the theme music of the media detail on screen, once, and keeps it going while navigating between
/// pages sharing the same theme (a show, its seasons and episodes). Stays quiet while a video player is open.
@MainActor
@Observable
final class ThemeMusicPlayer {
    static let shared = ThemeMusicPlayer()

    private static let releaseDelay: Duration = .milliseconds(600)
    private static let missingThemeDelay: Duration = .seconds(2)

    @ObservationIgnored private let makePlayer: (URL) -> any ThemeMusicOutput
    @ObservationIgnored private var player: (any ThemeMusicOutput)?
    @ObservationIgnored private var currentKey: String?
    @ObservationIgnored private var ownerID: UUID?
    @ObservationIgnored private var fadeTask: Task<Void, Never>?
    @ObservationIgnored private var pendingStopTask: Task<Void, Never>?
    @ObservationIgnored private var fadingOut: [ObjectIdentifier: (
        player: any ThemeMusicOutput,
        task: Task<Void, Never>,
    )] = [:]
    /// Observed by the detail pages, which request their theme again once the last player closes.
    private var openPlayers: Set<UUID> = []

    /// Changes whenever the theme is silenced or a video player opens or closes, so a theme looked up before
    /// that is not played after it.
    @ObservationIgnored private(set) var generation = 0

    init(makePlayer: @escaping (URL) -> any ThemeMusicOutput = { AVPlayer(url: $0) }) {
        self.makePlayer = makePlayer
    }

    var isPlaybackOpen: Bool {
        !openPlayers.isEmpty
    }

    func request(_ theme: ThemeMusic?, owner: UUID, volume: Float) {
        guard volume > 0 else {
            // Forgets the theme too, so turning theme music back on plays it again.
            pendingStopTask?.cancel()
            stopNow()
            currentKey = nil
            return
        }
        // The detail page stays on screen under the player, and can reload or reappear there.
        guard openPlayers.isEmpty else { return }
        ownerID = owner
        pendingStopTask?.cancel()

        guard let theme else {
            // Pages often get their theme only once their details load.
            scheduleStop(after: Self.missingThemeDelay)
            return
        }
        if theme.key == currentKey {
            if let player {
                fade(player, to: volume)
            }
            return
        }

        fadeOutCurrent()
        let player = makePlayer(theme.url)
        player.volume = 0
        player.play()
        self.player = player
        currentKey = theme.key
        fade(player, to: volume)
    }

    /// Requests a theme looked up since `generation` was read, unless the theme was silenced, a player opened or
    /// another page took over meanwhile.
    func requestLookup(_ theme: ThemeMusic?, owner: UUID, volume: Float, generation: Int) {
        guard generation == self.generation, owner == ownerID else { return }
        request(theme, owner: owner, volume: volume)
    }

    func release(owner: UUID) {
        guard owner == ownerID else { return }
        scheduleStop(after: Self.releaseDelay)
    }

    /// Stops right away but remembers the theme, so the page that played it does not start it over.
    func silence() {
        generation += 1
        pendingStopTask?.cancel()
        stopNow()
    }

    /// Keeps theme music off until every player that began has ended.
    func beginPlayback(_ id: UUID) {
        openPlayers.insert(id)
        silence()
    }

    func endPlayback(_ id: UUID) {
        guard openPlayers.remove(id) != nil else { return }
        generation += 1
    }

    private func scheduleStop(after delay: Duration) {
        pendingStopTask?.cancel()
        pendingStopTask = Task { [weak self] in
            try? await Task.sleep(for: delay)
            guard !Task.isCancelled, let self else { return }
            guard let player else {
                currentKey = nil
                return
            }
            fade(player, to: 0) { [weak self] in
                player.pause()
                self?.player = nil
                self?.currentKey = nil
            }
        }
    }

    private func stopNow() {
        fadeTask?.cancel()
        player?.pause()
        player = nil
        for (_, fading) in fadingOut {
            fading.task.cancel()
            fading.player.pause()
        }
        fadingOut = [:]
    }

    private func fadeOutCurrent() {
        fadeTask?.cancel()
        guard let player else { return }
        self.player = nil
        let id = ObjectIdentifier(player)
        let task = Task { [weak self] in
            await Self.ramp(player, to: 0, duration: 0.8)
            guard !Task.isCancelled else { return }
            player.pause()
            self?.fadingOut[id] = nil
        }
        fadingOut[id] = (player, task)
    }

    private func fade(_ player: any ThemeMusicOutput, to volume: Float, completion: (() -> Void)? = nil) {
        fadeTask?.cancel()
        fadeTask = Task {
            await Self.ramp(player, to: volume, duration: 1.2)
            guard !Task.isCancelled else { return }
            completion?()
        }
    }

    private static func ramp(_ player: any ThemeMusicOutput, to target: Float, duration: Double) async {
        let steps = 24
        let start = player.volume
        for step in 1 ... steps {
            try? await Task.sleep(for: .seconds(duration / Double(steps)))
            guard !Task.isCancelled else { return }
            player.volume = start + (target - start) * Float(step) / Float(steps)
        }
    }
}

private struct ThemeMusicModifier: ViewModifier {
    @Environment(SettingsManager.self) private var settingsManager
    @Environment(MediaServices.self) private var mediaServices
    @Environment(\.scenePhase) private var scenePhase
    @State private var ownerID = UUID()
    let media: MediaItem

    private struct Request: Equatable {
        let mediaID: String
        let themePath: String?
        let volume: ThemeMusicVolume
        /// A page opened while a player was open gets its theme once the player closes. A theme that playback
        /// silenced is still remembered, so it does not start over.
        let isPlaybackOpen: Bool
    }

    func body(content: Content) -> some View {
        content
            .task(id: Request(
                mediaID: media.id,
                themePath: media.themePath,
                volume: settingsManager.interface.themeMusicVolume,
                isPlaybackOpen: ThemeMusicPlayer.shared.isPlaybackOpen,
            )) {
                await requestTheme()
            }
            .onDisappear {
                ThemeMusicPlayer.shared.release(owner: ownerID)
            }
            .onChange(of: scenePhase) { _, phase in
                // The app keeps its audio session in the background for picture in picture.
                if phase == .background {
                    ThemeMusicPlayer.shared.silence()
                }
            }
    }

    private func requestTheme() async {
        let volume = settingsManager.interface.themeMusicVolume.level
        let generation = ThemeMusicPlayer.shared.generation
        // Requesting right away takes over from the previous page, so its theme keeps playing during the lookup.
        ThemeMusicPlayer.shared.request(theme(path: media.themePath), owner: ownerID, volume: volume)
        // Some providers fetch the theme separately, so nothing is requested while theme music is off.
        guard volume > 0 else { return }
        let path = await mediaServices.artwork.themePath(for: media)
        guard !Task.isCancelled, path != media.themePath else { return }
        // Playback may have started during the lookup.
        ThemeMusicPlayer.shared.requestLookup(
            theme(path: path),
            owner: ownerID,
            volume: volume,
            generation: generation,
        )
    }

    private func theme(path: String?) -> ThemeMusic? {
        path.flatMap { path in
            mediaServices.artwork.themeMusicURL(path: path).map {
                ThemeMusic(path: path, url: $0, server: mediaServices.identity)
            }
        }
    }
}

private struct ThemeMusicSuppressionModifier: ViewModifier {
    @State private var id = UUID()

    func body(content: Content) -> some View {
        content
            .onAppear { ThemeMusicPlayer.shared.beginPlayback(id) }
            .onDisappear { ThemeMusicPlayer.shared.endPlayback(id) }
    }
}

extension View {
    func themeMusic(for media: MediaItem) -> some View {
        modifier(ThemeMusicModifier(media: media))
    }

    /// Keeps theme music off while this video player is on screen.
    func suppressesThemeMusic() -> some View {
        modifier(ThemeMusicSuppressionModifier())
    }
}
