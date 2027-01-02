import Foundation

final class PlaybackRepository: PlexPlaybackServer {
    private let network: PlexServerNetworkClient
    private weak var context: PlexAPIContext?

    enum PlaybackState: String {
        case playing
        case buffering
        case paused
        case stopped
    }

    init(context: PlexAPIContext) throws {
        guard context.baseURLServer != nil else {
            throw PlexAPIError.missingConnection
        }

        guard context.authTokenServer != nil else {
            throw PlexAPIError.missingAuthToken
        }

        self.context = context
        network = PlexServerNetworkClient(context: context)
    }

    func setPreferredStreams(
        partId: Int,
        audioStreamId: Int? = nil,
        subtitleStreamId: Int? = nil,
        applyToAllParts: Bool = true,
    ) async throws {
        var queryItems: [URLQueryItem] = []

        if let audioStreamId {
            queryItems.append(URLQueryItem(name: "audioStreamID", value: String(audioStreamId)))
        }

        if let subtitleStreamId {
            queryItems.append(URLQueryItem(name: "subtitleStreamID", value: String(subtitleStreamId)))
        }

        queryItems.append(URLQueryItem(name: "allParts", value: applyToAllParts ? "1" : "0"))

        try await network.send(
            path: "/library/parts/\(partId)",
            queryItems: queryItems,
            method: "PUT",
        )
    }

    func setPreferredSubtitleStream(
        partId: Int,
        subtitleStreamId: Int?,
        applyToAllParts: Bool = true,
    ) async throws {
        try await setPreferredStreams(
            partId: partId,
            subtitleStreamId: subtitleStreamId ?? 0,
            applyToAllParts: applyToAllParts,
        )
    }

    func updateTimeline(
        ratingKey: String,
        state: PlaybackState,
        time: Int,
        duration: Int,
        sessionIdentifier: String,
        playQueueItemID: Int? = nil,
        includesKey: Bool = false,
    ) async throws -> PlexTimelineResponse {
        // Plex answers 400 when time exceeds duration, which the player position does by a few ms at the end.
        let reportedTime = duration > 0 ? min(time, duration) : time
        var queryItems = [
            URLQueryItem(name: "ratingKey", value: ratingKey),
            URLQueryItem(name: "state", value: state.rawValue),
            URLQueryItem(name: "time", value: String(reportedTime)),
            URLQueryItem(name: "duration", value: String(duration)),
        ]
        if includesKey {
            queryItems.append(URLQueryItem(name: "key", value: "/library/metadata/\(ratingKey)"))
        }
        if let playQueueItemID {
            queryItems.append(URLQueryItem(name: "playQueueItemID", value: String(playQueueItemID)))
        }

        return try await network.request(
            path: "/:/timeline",
            queryItems: queryItems,
            headers: [
                "X-Plex-Session-Identifier": sessionIdentifier,
            ],
        )
    }

    /// While Plex lists a deleted version of a title, it streams the others only to a session with a playback decision.
    func decideDirectPlay(of target: PlexPlaybackTarget, sessionIdentifier: String) async throws {
        let query = Self.decisionQuery(
            for: target,
            sessionIdentifier: sessionIdentifier,
            streamIdentifier: sessionIdentifier,
            profile: "add-direct-play-profile(type=videoProfile&container=*&videoCodec=*&audioCodec=*&subtitleCodec=*)",
        ) + [
            URLQueryItem(name: "protocol", value: "http"),
            URLQueryItem(name: "directPlay", value: "1"),
            URLQueryItem(name: "directStream", value: "1"),
            URLQueryItem(name: "subtitles", value: "auto"),
        ]
        try await network.send(path: Self.decisionPath, queryItems: query)
    }

    private static let decisionPath = "/video/:/transcode/universal/decision"

    /// What every decision asks for, whether the file is played as it is or converted.
    private static func decisionQuery(
        for target: PlexPlaybackTarget,
        sessionIdentifier: String,
        streamIdentifier: String,
        profile: String,
    ) -> [URLQueryItem] {
        [
            URLQueryItem(name: "hasMDE", value: "1"),
            URLQueryItem(name: "path", value: "/library/metadata/\(target.ratingKey)"),
            URLQueryItem(name: "mediaIndex", value: String(target.mediaIndex)),
            URLQueryItem(name: "partIndex", value: String(target.partIndex)),
            URLQueryItem(name: "directStreamAudio", value: "1"),
            URLQueryItem(name: "location", value: "lan"),
            URLQueryItem(name: "session", value: streamIdentifier),
            sessionQueryItem(sessionIdentifier),
            URLQueryItem(name: "X-Plex-Client-Profile-Name", value: "Generic"),
            URLQueryItem(name: "X-Plex-Client-Profile-Extra", value: profile),
        ]
    }

    static func sessionQueryItem(_ identifier: String) -> URLQueryItem {
        URLQueryItem(name: "X-Plex-Session-Identifier", value: identifier)
    }

    func transcodeURL(
        for target: PlexPlaybackTarget,
        quality: TranscodeQualityPreset,
        sessionIdentifier: String,
        transcodeIdentifier: String,
        audioStreamID: Int?,
        burnsSubtitles: Bool,
    ) async throws -> URL? {
        guard !quality.isOriginal else { return nil }
        let headers = ["Accept-Language": "en", "Accept": "application/json"]
        var query = transcodeQuery(
            for: target,
            quality: quality,
            sessionIdentifier: sessionIdentifier,
            transcodeIdentifier: transcodeIdentifier,
            audioStreamID: audioStreamID,
            burnsSubtitles: burnsSubtitles,
            usesTransportStreamFallback: false,
        )
        var decision: PlexTranscodeDecisionResponse = try await network.request(
            path: Self.decisionPath, queryItems: query, headers: headers,
        )
        guard decision.mediaContainer.allowsTranscode else { return nil }
        if decision.mediaContainer.selectedContainer?.lowercased() != "mp4" {
            query = transcodeQuery(
                for: target,
                quality: quality,
                sessionIdentifier: sessionIdentifier,
                transcodeIdentifier: transcodeIdentifier,
                audioStreamID: audioStreamID,
                burnsSubtitles: burnsSubtitles,
                usesTransportStreamFallback: true,
            )
            decision = try await network.request(path: Self.decisionPath, queryItems: query, headers: headers)
            guard decision.mediaContainer.allowsTranscode,
                  decision.mediaContainer.selectedContainer?.lowercased() == "mpegts"
            else { return nil }
        }
        guard let snapshot = try? context?.serverAccessSnapshot(),
              var components = URLComponents(
                  url: snapshot.baseURL.appendingPathComponent("video/:/transcode/universal/start.m3u8"),
                  resolvingAgainstBaseURL: false,
              )
        else { throw PlexAPIError.invalidURL }
        components.queryItems = query + [
            URLQueryItem(name: "X-Plex-Token", value: snapshot.authToken),
        ]
        guard let url = components.url else { throw PlexAPIError.invalidURL }
        return url
    }

    func pingTranscode(sessionIdentifier: String) async throws {
        try await network.send(
            path: "/video/:/transcode/universal/ping",
            queryItems: [URLQueryItem(name: "session", value: sessionIdentifier)],
        )
    }

    func stopTranscode(sessionIdentifier: String) async throws {
        do {
            try await network.send(
                path: "/video/:/transcode/universal/stop",
                queryItems: [URLQueryItem(name: "session", value: sessionIdentifier)],
            )
        } catch PlexAPIError.requestFailed(statusCode: 404) {
            // The server already ended the session, which is the outcome we asked for.
        }
    }

    private func transcodeQuery(
        for target: PlexPlaybackTarget,
        quality: TranscodeQualityPreset,
        sessionIdentifier: String,
        transcodeIdentifier: String,
        audioStreamID: Int?,
        burnsSubtitles: Bool,
        usesTransportStreamFallback: Bool,
    ) -> [URLQueryItem] {
        let bitrate = quality.maximumVideoBitrateKbps ?? 12000
        let videoTarget = if usesTransportStreamFallback {
            "add-transcode-target(type=videoProfile&context=streaming&protocol=hls&container=mpegts&videoCodec=h264&audioCodec=aac,ac3,eac3,mp3)"
        } else {
            "add-transcode-target(type=videoProfile&context=streaming&protocol=hls&container=mp4&videoCodec=h264,hevc&audioCodec=aac,ac3,eac3,mp3)"
        }
        let profile = [
            "add-settings(DirectPlayStreamSelection=true)",
            "add-limitation(scope=videoCodec&scopeName=*&type=upperBound&name=video.bitrate&value=\(bitrate)&replace=true)",
            videoTarget,
            "add-transcode-target(type=subtitleProfile&context=streaming&protocol=hls&container=webvtt&subtitleCodec=webvtt)",
        ].joined(separator: "+")
        var values = Self.decisionQuery(
            for: target,
            sessionIdentifier: sessionIdentifier,
            streamIdentifier: transcodeIdentifier,
            profile: profile,
        ) + [
            URLQueryItem(name: "protocol", value: "hls"),
            URLQueryItem(name: "fastSeek", value: "1"),
            URLQueryItem(name: "directPlay", value: "0"),
            URLQueryItem(name: "directStream", value: "0"),
            URLQueryItem(name: "maxVideoBitrate", value: String(bitrate)),
            URLQueryItem(name: "videoResolution", value: quality.plexVideoResolution),
            URLQueryItem(name: "videoQuality", value: quality.plexVideoQuality.map(String.init)),
            URLQueryItem(name: "subtitleSize", value: "100"),
            URLQueryItem(name: "audioBoost", value: "100"),
            URLQueryItem(name: "autoAdjustQuality", value: "0"),
            URLQueryItem(name: "mediaBufferSize", value: "102400"),
            URLQueryItem(name: "subtitles", value: burnsSubtitles ? "burn" : "none"),
            URLQueryItem(name: "X-Plex-Incomplete-Segments", value: "1"),
            URLQueryItem(name: "X-Plex-Features", value: "external-media,indirect-media"),
        ]
        if let audioStreamID {
            values.append(URLQueryItem(name: "audioStreamID", value: String(audioStreamID)))
        }
        return values
    }
}

private extension TranscodeQualityPreset {
    var plexVideoResolution: String? {
        switch self {
        case .original: nil
        case .p240_320: "420x240"
        case .p360_700: "640x360"
        case .p480_1_5mbps: "720x480"
        case .p720_2mbps, .p720_4mbps: "1280x720"
        case .p1080_8mbps, .p1080_12mbps: "1920x1080"
        }
    }

    var plexVideoQuality: Int? {
        switch self {
        case .original: nil
        case .p240_320: 30
        case .p360_700: 40
        case .p480_1_5mbps, .p720_2mbps, .p1080_8mbps: 60
        case .p1080_12mbps: 90
        case .p720_4mbps: 100
        }
    }
}

private nonisolated struct PlexTranscodeDecisionResponse: Decodable {
    let mediaContainer: MediaContainer

    struct MediaContainer: Decodable {
        let generalDecisionCode: Int?
        let transcodeDecisionCode: Int?
        let mdeDecisionCode: Int?
        let metadata: [Metadata]?

        var selectedContainer: String? {
            metadata?.first?.media?.first?.container
        }

        var allowsTranscode: Bool {
            let codes = [generalDecisionCode, transcodeDecisionCode, mdeDecisionCode].compactMap(\.self)
            guard !codes.contains(where: { $0 >= 2000 }) else { return false }
            if transcodeDecisionCode == 1000 || generalDecisionCode == 1000 {
                return false
            }
            return transcodeDecisionCode == 1001 || generalDecisionCode == 1001 || !codes.isEmpty
        }

        struct Metadata: Decodable {
            let media: [Media]?

            struct Media: Decodable {
                let container: String?
            }

            private enum CodingKeys: String, CodingKey {
                case media = "Media"
            }
        }

        private enum CodingKeys: String, CodingKey {
            case generalDecisionCode
            case transcodeDecisionCode
            case mdeDecisionCode
            case metadata = "Metadata"
        }

        init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            generalDecisionCode = container.flexibleInt(forKey: .generalDecisionCode)
            transcodeDecisionCode = container.flexibleInt(forKey: .transcodeDecisionCode)
            mdeDecisionCode = container.flexibleInt(forKey: .mdeDecisionCode)
            metadata = try container.decodeIfPresent([Metadata].self, forKey: .metadata)
        }
    }

    private enum CodingKeys: String, CodingKey {
        case mediaContainer = "MediaContainer"
    }
}

private nonisolated extension KeyedDecodingContainer {
    func flexibleInt(forKey key: Key) -> Int? {
        if let value = try? decode(Int.self, forKey: key) {
            return value
        }
        if let value = try? decode(String.self, forKey: key) {
            return Int(value)
        }
        return nil
    }
}
