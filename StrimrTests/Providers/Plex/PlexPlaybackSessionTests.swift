import Foundation
@testable import Strimr
import Testing

@MainActor
struct PlexPlaybackSessionTests {
    private let fileURL = URL(string: "https://plex.example.com:32400/library/parts/301/file.mkv?X-Plex-Token=token")!
    private let target = PlexPlaybackTarget(ratingKey: "101", mediaIndex: 1, partIndex: 0)
    private let server = FakePlaybackServer()
    private let clock = Clock()

    @Test func `streams the original file with the session the server decided on`() async throws {
        let session = makeSession()

        let stream = try await open(session, quality: .original)

        #expect(server.decisions == [.init(target: target, sessionIdentifier: session.id)])
        #expect(stream.method == .directPlay)
        #expect(stream.url.query()?.contains("X-Plex-Session-Identifier=\(session.id)") == true)
        #expect(stream.url.query()?.contains("X-Plex-Token=token") == true)
        #expect(stream.fallbackMessage == nil)
    }

    @Test func `opens the plain file without asking when no decision is needed`() async throws {
        let session = makeSession()

        let stream = try await open(session, quality: .original, needsDecision: false)
        clock.date += 600
        try await session.report(.playing, position: 10, duration: 100, playQueueItemID: nil)

        #expect(stream.url == fileURL)
        #expect(stream.method == .directPlay)
        #expect(server.decisions.isEmpty)
        #expect(server.reports.count == 1)
    }

    @Test func `plays the plain file when the decision fails`() async throws {
        server.failsDecisions = true

        let stream = try await open(makeSession(), quality: .original)

        #expect(stream.url == fileURL)
        #expect(stream.method == .directPlay)
    }

    @Test func `keeps the original when it already satisfies the quality`() async throws {
        let stream = try await open(makeSession(), quality: .p720_4mbps, fileSatisfiesQuality: true)

        #expect(server.transcodeCount == 0)
        #expect(stream.method == .directPlay)
        #expect(stream.effectiveQuality == .p720_4mbps)
        #expect(stream.fallbackMessage == nil)
    }

    @Test func `converts for a lower quality`() async throws {
        server.transcodeURL = URL(string: "https://plex.example.com:32400/start.m3u8")

        let stream = try await open(makeSession(), quality: .p720_4mbps)

        #expect(stream.url == server.transcodeURL)
        #expect(stream.method == .transcode)
        #expect(stream.transcodeIdentifier != nil)
        #expect(server.decisions.isEmpty)
    }

    @Test func `falls back to the original when the server can't convert`() async throws {
        let stream = try await open(makeSession(), quality: .p720_4mbps)

        #expect(stream.method == .directPlay)
        #expect(stream.effectiveQuality == .original)
        #expect(stream.fallbackMessage != nil)
        #expect(server.decisions.count == 1)
    }

    @Test func `asks again only after a long gap between reports`() async throws {
        let session = makeSession()
        _ = try await open(session, quality: .original)

        clock.date += 30
        try await session.report(.paused, position: 10, duration: 100, playQueueItemID: nil)
        clock.date += 30
        try await session.report(.playing, position: 10, duration: 100, playQueueItemID: nil)
        #expect(server.decisions.count == 1)

        clock.date += 600
        try await session.report(.playing, position: 10, duration: 100, playQueueItemID: nil)
        #expect(server.decisions.count == 2)
        #expect(server.decisions.last == .init(target: target, sessionIdentifier: session.id))
    }

    @Test func `asks again at the next report after a failed renewal`() async throws {
        let session = makeSession()
        _ = try await open(session, quality: .original)
        clock.date += 600
        server.failsDecisions = true
        try await session.report(.playing, position: 10, duration: 100, playQueueItemID: nil)
        #expect(server.reports.count == 1)

        server.failsDecisions = false
        clock.date += 10
        try await session.report(.playing, position: 20, duration: 100, playQueueItemID: nil)
        clock.date += 10
        try await session.report(.playing, position: 30, duration: 100, playQueueItemID: nil)

        #expect(server.decisions.count == 2)
        #expect(server.reports.count == 3)
    }

    @Test func `ends with the stopped report and asks for nothing more`() async throws {
        let session = makeSession()
        _ = try await open(session, quality: .original)
        clock.date += 600

        try await session.report(.stopped, position: 12.5, duration: 100, playQueueItemID: 7)

        #expect(session.hasEnded)
        #expect(server.decisions.count == 1)
        #expect(server.reports == [
            .init(ratingKey: "101", state: .stopped, time: 12500, duration: 100_000, sessionIdentifier: session.id),
        ])
    }

    @Test func `sends no late report when playback stops during a renewal`() async throws {
        let session = makeSession()
        _ = try await open(session, quality: .original)
        clock.date += 600
        server.duringNextDecision = {
            try await session.report(.stopped, position: 10, duration: 100, playQueueItemID: nil)
        }

        try await session.report(.playing, position: 10, duration: 100, playQueueItemID: nil)

        #expect(server.reports.map(\.state) == [.stopped])
    }

    @Test func `keeps the new version when it opens during a renewal`() async throws {
        let session = makeSession()
        let other = PlexPlaybackTarget(ratingKey: "101", mediaIndex: 0, partIndex: 0)
        _ = try await open(session, quality: .original)
        clock.date += 600
        server.duringNextDecision = {
            _ = try await open(session, quality: .original, target: other)
        }
        try await session.report(.playing, position: 10, duration: 100, playQueueItemID: nil)

        clock.date += 600
        try await session.report(.playing, position: 20, duration: 100, playQueueItemID: nil)

        #expect(server.decisions.last?.target == other)
    }

    private func makeSession() -> PlexPlaybackSession {
        PlexPlaybackSession(ratingKey: "101", server: server, now: { [clock] in clock.date })
    }

    private func open(
        _ session: PlexPlaybackSession,
        quality: TranscodeQualityPreset,
        needsDecision: Bool = true,
        fileSatisfiesQuality: Bool = false,
        target: PlexPlaybackTarget? = nil,
    ) async throws -> PlexPlaybackSession.Stream {
        try await session.open(
            target ?? self.target,
            fileURL: fileURL,
            needsDecision: needsDecision,
            quality: quality,
            fileSatisfiesQuality: fileSatisfiesQuality,
            audioStreamID: nil,
            burnsSubtitles: false,
        )
    }
}

private final class Clock {
    var date = Date(timeIntervalSince1970: 1_700_000_000)
}

private final class FakePlaybackServer: PlexPlaybackServer {
    struct Decision: Equatable {
        let target: PlexPlaybackTarget
        let sessionIdentifier: String
    }

    struct Report: Equatable {
        let ratingKey: String
        let state: PlaybackRepository.PlaybackState
        let time: Int
        let duration: Int
        let sessionIdentifier: String
    }

    var failsDecisions = false
    var duringNextDecision: (() async throws -> Void)?
    var transcodeURL: URL?
    private(set) var decisions: [Decision] = []
    private(set) var transcodeCount = 0
    private(set) var reports: [Report] = []

    func decideDirectPlay(of target: PlexPlaybackTarget, sessionIdentifier: String) async throws {
        if failsDecisions {
            throw PlexAPIError.requestFailed(statusCode: 500)
        }
        decisions.append(Decision(target: target, sessionIdentifier: sessionIdentifier))
        if let action = duringNextDecision {
            duringNextDecision = nil
            try await action()
        }
    }

    func transcodeURL(
        for _: PlexPlaybackTarget,
        quality _: TranscodeQualityPreset,
        sessionIdentifier _: String,
        transcodeIdentifier _: String,
        audioStreamID _: Int?,
        burnsSubtitles _: Bool,
    ) async throws -> URL? {
        transcodeCount += 1
        return transcodeURL
    }

    func updateTimeline(
        ratingKey: String,
        state: PlaybackRepository.PlaybackState,
        time: Int,
        duration: Int,
        sessionIdentifier: String,
        playQueueItemID _: Int?,
        includesKey _: Bool,
    ) async throws -> PlexTimelineResponse {
        reports.append(Report(
            ratingKey: ratingKey, state: state, time: time, duration: duration, sessionIdentifier: sessionIdentifier,
        ))
        return try JSONDecoder().decode(PlexTimelineResponse.self, from: Data(#"{"MediaContainer":{}}"#.utf8))
    }
}
