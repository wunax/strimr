import Foundation

/// The file of a title a playback opens, by its position in Plex's `Media` and `Part` lists.
nonisolated struct PlexPlaybackTarget: Equatable, Sendable {
    let ratingKey: String
    let mediaIndex: Int
    let partIndex: Int
}

/// The server calls a playback makes.
protocol PlexPlaybackServer {
    func decideDirectPlay(of target: PlexPlaybackTarget, sessionIdentifier: String) async throws
    func transcodeURL(
        for target: PlexPlaybackTarget,
        quality: TranscodeQualityPreset,
        sessionIdentifier: String,
        transcodeIdentifier: String,
        audioStreamID: Int?,
        burnsSubtitles: Bool,
    ) async throws -> URL?
    func updateTimeline(
        ratingKey: String,
        state: PlaybackRepository.PlaybackState,
        time: Int,
        duration: Int,
        sessionIdentifier: String,
        playQueueItemID: Int?,
        includesKey: Bool,
    ) async throws -> PlexTimelineResponse
}

/// One playback of a title, from opening it until it stops. Changing the quality, version or file keeps the session,
/// so the server doesn't count a second stream.
final class PlexPlaybackSession {
    struct Stream {
        let url: URL
        let method: PlaybackMethod
        let transcodeIdentifier: String?
        let effectiveQuality: TranscodeQualityPreset
        let fallbackMessage: String?
    }

    /// Plex forgets a decision after about five minutes without a report, such as while the device slept.
    private static let decisionLifetime: TimeInterval = 120

    let id = UUID().uuidString
    let ratingKey: String
    private(set) var hasEnded = false

    private let server: any PlexPlaybackServer
    private let now: () -> Date
    private var decidedTarget: PlexPlaybackTarget?
    private var lastContactAt = Date.distantPast
    private var hasCapturedRenewalFailure = false

    init(ratingKey: String, server: any PlexPlaybackServer, now: @escaping () -> Date = Date.init) {
        self.ratingKey = ratingKey
        self.server = server
        self.now = now
    }

    /// Without `needsDecision` the file opens right away: only some titles need one, and it costs a request.
    func open(
        _ target: PlexPlaybackTarget,
        fileURL: URL,
        needsDecision: Bool,
        quality: TranscodeQualityPreset,
        fileSatisfiesQuality: Bool,
        audioStreamID: Int?,
        burnsSubtitles: Bool,
    ) async throws -> Stream {
        let needsTranscode = !quality.isOriginal && !fileSatisfiesQuality
        if needsTranscode, let stream = try await transcode(
            target, quality: quality, audioStreamID: audioStreamID, burnsSubtitles: burnsSubtitles,
        ) {
            decidedTarget = nil
            return stream
        }
        return try await Stream(
            url: directPlayURL(for: target, fileURL: fileURL, needsDecision: needsDecision),
            method: .directPlay,
            transcodeIdentifier: nil,
            effectiveQuality: needsTranscode ? .original : quality,
            fallbackMessage: needsTranscode ? String(localized: "player.quality.fallback") : nil,
        )
    }

    func report(
        _ state: PlaybackRepository.PlaybackState,
        position: TimeInterval,
        duration: TimeInterval?,
        playQueueItemID: Int?,
    ) async throws {
        var isDecisionCurrent = true
        if state == .stopped {
            hasEnded = true
        } else {
            let hadEnded = hasEnded
            isDecisionCurrent = await renewDecisionIfNeeded()
            guard hasEnded == hadEnded else { return }
        }
        _ = try await server.updateTimeline(
            ratingKey: ratingKey,
            state: state,
            time: max(0, Int(position * 1000)),
            duration: max(0, Int((duration ?? 0) * 1000)),
            sessionIdentifier: id,
            playQueueItemID: playQueueItemID,
            includesKey: false,
        )
        // After a failed renewal the gap stays, so the next report asks again.
        if isDecisionCurrent {
            lastContactAt = now()
        }
    }

    private func transcode(
        _ target: PlexPlaybackTarget,
        quality: TranscodeQualityPreset,
        audioStreamID: Int?,
        burnsSubtitles: Bool,
    ) async throws -> Stream? {
        let transcodeIdentifier = UUID().uuidString
        do {
            guard let url = try await server.transcodeURL(
                for: target,
                quality: quality,
                sessionIdentifier: id,
                transcodeIdentifier: transcodeIdentifier,
                audioStreamID: audioStreamID,
                burnsSubtitles: burnsSubtitles,
            ) else { return nil }
            return Stream(
                url: url,
                method: .transcode,
                transcodeIdentifier: transcodeIdentifier,
                effectiveQuality: quality,
                fallbackMessage: nil,
            )
        } catch {
            guard !Task.isCancelled, !error.isCancellation else { throw error }
            ErrorReporter.capture(error)
            return nil
        }
    }

    /// Without a decision the plain file address still works for most titles, so a failed request doesn't stop
    /// playback.
    private func directPlayURL(
        for target: PlexPlaybackTarget,
        fileURL: URL,
        needsDecision: Bool,
    ) async throws -> URL {
        guard needsDecision else {
            decidedTarget = nil
            return fileURL
        }
        do {
            try await decide(target)
            return fileURL.appending(queryItems: [PlaybackRepository.sessionQueryItem(id)])
        } catch {
            guard !Task.isCancelled, !error.isCancellation else { throw error }
            ErrorReporter.capture(error)
            return fileURL
        }
    }

    private func decide(_ target: PlexPlaybackTarget) async throws {
        decidedTarget = nil
        try await server.decideDirectPlay(of: target, sessionIdentifier: id)
        decidedTarget = target
        lastContactAt = now()
    }

    /// False when the decision may have expired and could not be renewed.
    private func renewDecisionIfNeeded() async -> Bool {
        guard let target = decidedTarget, now().timeIntervalSince(lastContactAt) > Self.decisionLifetime else {
            return true
        }
        do {
            try await server.decideDirectPlay(of: target, sessionIdentifier: id)
            lastContactAt = now()
            hasCapturedRenewalFailure = false
            return true
        } catch {
            guard !Task.isCancelled, !error.isCancellation else { return false }
            if !hasCapturedRenewalFailure {
                hasCapturedRenewalFailure = true
                ErrorReporter.capture(error)
            }
            return false
        }
    }
}
