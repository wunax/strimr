import Foundation

private nonisolated extension BinaryInteger {
    /// `Double(Int.max)` rounds up to 2^63, so a range check against it still lets `Int(_:)` trap on that value;
    /// `exactly` returns nil instead for any value out of range or not finite.
    init?(truncating value: Double) {
        self.init(exactly: value.rounded(.towardZero))
    }
}

private nonisolated extension KeyedDecodingContainer {
    /// Failed `decode` calls build a `DecodingError` with its full coding path, which is costly in large payloads; most
    /// optional Plex keys are absent, so check presence before trying each type.
    func hasPlexValue(forKey key: Key) -> Bool {
        contains(key) && (try? decodeNil(forKey: key)) == false
    }

    func decodePlexStringIfPresent(forKey key: Key) -> String? {
        guard hasPlexValue(forKey: key) else { return nil }
        if let value = try? decode(String.self, forKey: key) {
            return value
        }
        if let value = try? decode(Int.self, forKey: key) {
            return String(value)
        }
        if let value = try? decode(Double.self, forKey: key) {
            return String(value)
        }
        if let value = try? decode(Bool.self, forKey: key) {
            return value ? "true" : "false"
        }
        return nil
    }

    func decodePlexIntIfPresent(forKey key: Key) -> Int? {
        guard hasPlexValue(forKey: key) else { return nil }
        if let value = try? decode(Int.self, forKey: key) {
            return value
        }
        if let value = try? decode(String.self, forKey: key) {
            let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
            if let integer = Int(trimmed) {
                return integer
            }
            if let decimal = Double(trimmed) {
                return Int(truncating: decimal)
            }
        }
        if let value = try? decode(Double.self, forKey: key) {
            return Int(truncating: value)
        }
        return nil
    }

    func decodePlexInt64IfPresent(forKey key: Key) -> Int64? {
        guard hasPlexValue(forKey: key) else { return nil }
        if let value = try? decode(Int64.self, forKey: key) {
            return value
        }
        if let value = try? decode(String.self, forKey: key) {
            let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
            if let integer = Int64(trimmed) {
                return integer
            }
            if let decimal = Double(trimmed) {
                return Int64(truncating: decimal)
            }
        }
        if let value = try? decode(Double.self, forKey: key) {
            return Int64(truncating: value)
        }
        return nil
    }

    func decodePlexDoubleIfPresent(forKey key: Key) -> Double? {
        guard hasPlexValue(forKey: key) else { return nil }
        if let value = try? decode(Double.self, forKey: key) {
            return value
        }
        if let value = try? decode(String.self, forKey: key) {
            return Double(value.trimmingCharacters(in: .whitespacesAndNewlines))
        }
        return nil
    }

    func decodePlexBoolIfPresent(forKey key: Key) -> Bool? {
        guard hasPlexValue(forKey: key) else { return nil }
        if let value = try? decode(Bool.self, forKey: key) {
            return value
        }
        if let value = try? decode(Int.self, forKey: key) {
            return value != 0
        }
        if let value = try? decode(Double.self, forKey: key) {
            return value != 0
        }
        if let value = try? decode(String.self, forKey: key) {
            switch value.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
            case "true", "yes", "y", "on", "1":
                return true
            case "false", "no", "n", "off", "0", "":
                return false
            default:
                return nil
            }
        }

        return nil
    }
}

nonisolated enum PlexItemType: String, Codable, Hashable, Sendable {
    case movie
    case show
    case season
    case episode
    case clip
    case collection
    case playlist
    case unknown

    var isSupported: Bool {
        self != .unknown
    }

    var isPlayable: Bool {
        switch self {
        case .movie, .show, .season, .episode, .clip:
            true
        case .collection, .playlist, .unknown:
            false
        }
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if let rawValue = try? container.decode(String.self) {
            self = PlexItemType(rawValue: rawValue.lowercased()) ?? .unknown
            return
        }
        if let rawValue = try? container.decode(Int.self) {
            self = switch rawValue {
            case 1: .movie
            case 2: .show
            case 3: .season
            case 4: .episode
            case 12: .clip
            case 15, 16: .playlist
            case 18: .collection
            default: .unknown
            }
            return
        }
        self = .unknown
    }
}

nonisolated extension PlexItemType {
    var mediaKind: MediaKind {
        switch self {
        case .movie: .movie
        case .show: .series
        case .season: .season
        case .episode: .episode
        case .clip: .clip
        case .collection: .collection
        case .playlist: .playlist
        case .unknown: .unknown
        }
    }
}

extension MediaKind {
    var plexType: PlexItemType {
        switch self {
        case .movie: .movie
        case .series: .show
        case .season: .season
        case .episode: .episode
        case .clip: .clip
        case .collection: .collection
        case .playlist: .playlist
        case .folder, .unknown: .unknown
        }
    }
}

nonisolated struct PlexHub: Codable, Equatable {
    let hubKey: String?
    let key: String
    let title: String
    let hubIdentifier: String
    let type: String?
    let size: Int
    let more: Bool?
    let metadata: [PlexItem]?

    private enum CodingKeys: String, CodingKey {
        case hubKey, key, title, hubIdentifier, type, size, more
        case metadata = "Metadata"
    }
}

nonisolated extension PlexHub {
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        hubKey = try container.decodeIfPresent(String.self, forKey: .hubKey)
        key = try container.decode(String.self, forKey: .key)
        title = try container.decode(String.self, forKey: .title)
        hubIdentifier = try container.decode(String.self, forKey: .hubIdentifier)
        type = container.decodePlexStringIfPresent(forKey: .type)
        metadata = try container.decodeLossyArrayIfPresent(PlexItem.self, forKey: .metadata)
        size = container.decodePlexIntIfPresent(forKey: .size) ?? metadata?.count ?? 0
        more = container.decodePlexBoolIfPresent(forKey: .more)
    }
}

nonisolated struct PlexSection: Codable, Equatable {
    let agent: String
    let key: String
    let type: PlexItemType
    let title: String
    /// 0 when the library is on the home screen, 1 when excluded from it, 2 when also excluded from search.
    let hidden: Int?

    private enum CodingKeys: String, CodingKey {
        case agent, key, type, title, hidden
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        agent = try container.decode(String.self, forKey: .agent)
        key = try container.decode(String.self, forKey: .key)
        type = try container.decode(PlexItemType.self, forKey: .type)
        title = try container.decode(String.self, forKey: .title)
        hidden = container.decodePlexIntIfPresent(forKey: .hidden)
    }
}

nonisolated struct PlexSectionItemMeta: Codable, Equatable {
    let type: [PlexSectionItemMetaType]

    private enum CodingKeys: String, CodingKey {
        case type = "Type"
    }
}

nonisolated struct PlexSectionItemMetaType: Codable, Equatable {
    let key: String
    let type: PlexItemType
    let title: String
    let active: Bool?
    let filter: [PlexSectionItemFilter]?
    let sort: [PlexSectionItemSort]?

    private enum CodingKeys: String, CodingKey {
        case key, type, title, active
        case filter = "Filter"
        case sort = "Sort"
    }
}

nonisolated struct PlexSectionItemFilter: Codable, Equatable {
    let filter: String
    let filterType: String
    let key: String
    let title: String
    let type: String

    var isBoolean: Bool {
        filterType.lowercased() == "boolean"
    }
}

nonisolated enum PlexSortDirection: String, Codable {
    case asc
    case desc

    var opposite: PlexSortDirection {
        switch self {
        case .asc:
            .desc
        case .desc:
            .asc
        }
    }
}

nonisolated struct PlexSectionItemSort: Codable, Equatable {
    let active: Bool?
    let activeDirection: PlexSortDirection?
    let defaultDirection: PlexSortDirection
    let defaultValue: PlexSortDirection?
    let descKey: String
    let key: String
    let title: String

    private enum CodingKeys: String, CodingKey {
        case active
        case activeDirection
        case defaultDirection
        case defaultValue = "default"
        case descKey
        case key
        case title
    }
}

nonisolated struct PlexTag: Codable, Equatable {
    let tag: String
}

nonisolated struct PlexTagPerson: Codable, Equatable {
    let id: Int?
    let tag: String
    let role: String?
    let thumb: String?
}

nonisolated struct PlexPersonDirectory: Codable, Equatable {
    let id: Int
    let filter: String?
    let tag: String
    let tagType: Int?
    let tagKey: String?
    let thumb: String?
}

nonisolated struct PlexImage: Codable, Equatable {
    let alt: String
    let type: String
    let url: URL
}

nonisolated struct PlexRating: Codable, Equatable {
    let image: String
    let value: Double
    let type: String
}

nonisolated struct PlexGuid: Codable, Equatable {
    let id: String
}

nonisolated struct PlexMarkerAttributes: Codable, Equatable {
    let id: Int
    let version: Int?
}

nonisolated enum PlexMarkerType: String, Codable {
    case intro
    case credits
    /// Added by the Plex DVR commercial detection on recordings.
    case commercial
    case unknown

    init(from decoder: Decoder) throws {
        let value = try decoder.singleValueContainer().decode(String.self)
        self = Self(rawValue: value) ?? .unknown
    }
}

nonisolated struct PlexMarker: Codable, Equatable {
    let id: Int
    let type: PlexMarkerType
    let startTimeOffset: Int
    let endTimeOffset: Int
    let isFinal: Bool?
    let attributes: PlexMarkerAttributes?

    var startTime: Double {
        Double(startTimeOffset) / 1000
    }

    var endTime: Double {
        Double(endTimeOffset) / 1000
    }

    var isIntro: Bool {
        if case .intro = type {
            return true
        }
        return false
    }

    var isCredits: Bool {
        if case .credits = type {
            return true
        }
        return false
    }

    var skipSegment: SkipSegment? {
        let kind: SkipSegment.Kind
        switch type {
        case .intro: kind = .intro
        case .credits: kind = .credits
        case .commercial: kind = .commercial
        case .unknown: return nil
        }
        return SkipSegment(id: String(id), kind: kind, startTime: startTime, endTime: endTime)
    }

    func contains(time: Double) -> Bool {
        time >= startTime && time <= endTime
    }

    private enum CodingKeys: String, CodingKey {
        case id, type, startTimeOffset, endTimeOffset
        case attributes = "Attributes"
        case isFinal = "final"
    }
}

nonisolated struct PlexChapter: Codable, Equatable, Hashable {
    let id: Int
    let index: Int
    let startTimeOffset: Int
    let endTimeOffset: Int
    let thumb: String?

    var stableID: String {
        "\(index)-\(startTimeOffset)"
    }

    var startTime: Double {
        Double(startTimeOffset) / 1000
    }

    var endTime: Double {
        Double(endTimeOffset) / 1000
    }

    var isValid: Bool {
        startTimeOffset >= 0 && endTimeOffset > startTimeOffset
    }

    func contains(time: Double) -> Bool {
        time >= startTime && time < endTime
    }
}

nonisolated struct PlexPartStream: Codable, Equatable, Hashable {
    enum PlexPartStreamType: Int, Codable, Equatable {
        case unknown = 0
        case video = 1
        case audio = 2
        case subtitle = 3

        init(from decoder: Decoder) throws {
            let container = try decoder.singleValueContainer()
            if let rawValue = try? container.decode(Int.self) {
                self = PlexPartStreamType(rawValue: rawValue) ?? .unknown
                return
            }
            if let rawValue = try? container.decode(String.self) {
                self = switch rawValue.lowercased() {
                case "1", "video": .video
                case "2", "audio": .audio
                case "3", "subtitle", "subtitles": .subtitle
                default: .unknown
                }
                return
            }
            self = .unknown
        }

        func encode(to encoder: Encoder) throws {
            var container = encoder.singleValueContainer()
            try container.encode(rawValue)
        }
    }

    let id: Int?
    let index: Int?
    let codec: String
    let streamType: PlexPartStreamType
    let selected: Bool?
    let title: String?
    let displayTitle: String
    let extendedDisplayTitle: String?
    let key: String?
    let language: String?
    let languageCode: String?
    let languageTag: String?
    let forced: Bool?
    let hearingImpaired: Bool?
    let isDefault: Bool?
    let bitrate: Int?
    let codecID: String?
    let profile: String?
    let level: Int?
    let dub: Bool?
    let original: Bool?
    let width: Int?
    let height: Int?
    let codedWidth: Int?
    let codedHeight: Int?
    let frameRate: Double?
    let scanType: String?
    let anamorphic: Bool?
    let bitDepth: Int?
    let refFrames: Int?
    let pixelFormat: String?
    let colorSpace: String?
    let colorRange: String?
    let colorPrimaries: String?
    let colorTransfer: String?
    let chromaSubsampling: String?
    let chromaLocation: String?
    let pixelAspectRatio: String?
    let channels: Int?
    let audioChannelLayout: String?
    let samplingRate: Int?
    let streamIdentifier: String?
    let format: String?
    let providerTitle: String?
    let score: Int?
    let transient: Bool?
    let sourceKey: String?
    let comment: String?
    let descriptions: Bool?
    let headerCompression: Bool?
    let dolbyVisionPresent: Bool?
    let dolbyVisionProfile: Int?
    let dolbyVisionLevel: Int?
    let dolbyVisionVersion: String?
    let dolbyVisionCompatibilityID: Int?
    let dolbyVisionBaseLayerPresent: Bool?
    let dolbyVisionEnhancementLayerPresent: Bool?
    let dolbyVisionRPUPresent: Bool?

    private enum CodingKeys: String, CodingKey {
        case id, index, codec, streamType, selected, title, displayTitle, extendedDisplayTitle, key, language
        case languageCode, languageTag, forced, hearingImpaired
        case isDefault = "default"
        case bitrate, codecID, profile, level, dub, original, width, height, codedWidth, codedHeight, frameRate
        case scanType, anamorphic, bitDepth, refFrames, pixelFormat, colorSpace, colorRange, colorPrimaries
        case colorTransfer = "colorTrc"
        case chromaSubsampling, chromaLocation, pixelAspectRatio, channels, audioChannelLayout, samplingRate
        case streamIdentifier, format, providerTitle, score, transient, sourceKey, comment, descriptions
        case headerCompression
        case dolbyVisionPresent = "DOVIPresent"
        case dolbyVisionProfile = "DOVIProfile"
        case dolbyVisionLevel = "DOVILevel"
        case dolbyVisionVersion = "DOVIVersion"
        case dolbyVisionCompatibilityID = "DOVIBLCompatID"
        case dolbyVisionBaseLayerPresent = "DOVIBLPresent"
        case dolbyVisionEnhancementLayerPresent = "DOVIELPresent"
        case dolbyVisionRPUPresent = "DOVIRPUPresent"
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let title = container.decodePlexStringIfPresent(forKey: .title)
        let codec = container.decodePlexStringIfPresent(forKey: .codec) ?? ""

        id = container.decodePlexIntIfPresent(forKey: .id)
        index = container.decodePlexIntIfPresent(forKey: .index)
        self.codec = codec
        streamType = (try? container.decode(PlexPartStreamType.self, forKey: .streamType)) ?? .unknown
        selected = container.decodePlexBoolIfPresent(forKey: .selected)
        self.title = title
        displayTitle = container.decodePlexStringIfPresent(forKey: .displayTitle) ?? title ?? codec
        extendedDisplayTitle = container.decodePlexStringIfPresent(forKey: .extendedDisplayTitle)
        key = container.decodePlexStringIfPresent(forKey: .key)
        language = container.decodePlexStringIfPresent(forKey: .language)
        languageCode = container.decodePlexStringIfPresent(forKey: .languageCode)
        languageTag = container.decodePlexStringIfPresent(forKey: .languageTag)
        forced = container.decodePlexBoolIfPresent(forKey: .forced)
        hearingImpaired = container.decodePlexBoolIfPresent(forKey: .hearingImpaired)
        isDefault = container.decodePlexBoolIfPresent(forKey: .isDefault)
        bitrate = container.decodePlexIntIfPresent(forKey: .bitrate)
        codecID = container.decodePlexStringIfPresent(forKey: .codecID)
        profile = container.decodePlexStringIfPresent(forKey: .profile)
        level = container.decodePlexIntIfPresent(forKey: .level)
        dub = container.decodePlexBoolIfPresent(forKey: .dub)
        original = container.decodePlexBoolIfPresent(forKey: .original)
        width = container.decodePlexIntIfPresent(forKey: .width)
        height = container.decodePlexIntIfPresent(forKey: .height)
        codedWidth = container.decodePlexIntIfPresent(forKey: .codedWidth)
        codedHeight = container.decodePlexIntIfPresent(forKey: .codedHeight)
        frameRate = container.decodePlexDoubleIfPresent(forKey: .frameRate)
        scanType = container.decodePlexStringIfPresent(forKey: .scanType)
        anamorphic = container.decodePlexBoolIfPresent(forKey: .anamorphic)
        bitDepth = container.decodePlexIntIfPresent(forKey: .bitDepth)
        refFrames = container.decodePlexIntIfPresent(forKey: .refFrames)
        pixelFormat = container.decodePlexStringIfPresent(forKey: .pixelFormat)
        colorSpace = container.decodePlexStringIfPresent(forKey: .colorSpace)
        colorRange = container.decodePlexStringIfPresent(forKey: .colorRange)
        colorPrimaries = container.decodePlexStringIfPresent(forKey: .colorPrimaries)
        colorTransfer = container.decodePlexStringIfPresent(forKey: .colorTransfer)
        chromaSubsampling = container.decodePlexStringIfPresent(forKey: .chromaSubsampling)
        chromaLocation = container.decodePlexStringIfPresent(forKey: .chromaLocation)
        pixelAspectRatio = container.decodePlexStringIfPresent(forKey: .pixelAspectRatio)
        channels = container.decodePlexIntIfPresent(forKey: .channels)
        audioChannelLayout = container.decodePlexStringIfPresent(forKey: .audioChannelLayout)
        samplingRate = container.decodePlexIntIfPresent(forKey: .samplingRate)
        streamIdentifier = container.decodePlexStringIfPresent(forKey: .streamIdentifier)
        format = container.decodePlexStringIfPresent(forKey: .format)
        providerTitle = container.decodePlexStringIfPresent(forKey: .providerTitle)
        score = container.decodePlexIntIfPresent(forKey: .score)
        transient = container.decodePlexBoolIfPresent(forKey: .transient)
        sourceKey = container.decodePlexStringIfPresent(forKey: .sourceKey)
        comment = container.decodePlexStringIfPresent(forKey: .comment)
        descriptions = container.decodePlexBoolIfPresent(forKey: .descriptions)
        headerCompression = container.decodePlexBoolIfPresent(forKey: .headerCompression)
        dolbyVisionPresent = container.decodePlexBoolIfPresent(forKey: .dolbyVisionPresent)
        dolbyVisionProfile = container.decodePlexIntIfPresent(forKey: .dolbyVisionProfile)
        dolbyVisionLevel = container.decodePlexIntIfPresent(forKey: .dolbyVisionLevel)
        dolbyVisionVersion = container.decodePlexStringIfPresent(forKey: .dolbyVisionVersion)
        dolbyVisionCompatibilityID = container.decodePlexIntIfPresent(forKey: .dolbyVisionCompatibilityID)
        dolbyVisionBaseLayerPresent = container.decodePlexBoolIfPresent(forKey: .dolbyVisionBaseLayerPresent)
        dolbyVisionEnhancementLayerPresent = container.decodePlexBoolIfPresent(
            forKey: .dolbyVisionEnhancementLayerPresent,
        )
        dolbyVisionRPUPresent = container.decodePlexBoolIfPresent(forKey: .dolbyVisionRPUPresent)
    }
}

extension MediaTrackMetadata {
    init?(plexStream: PlexPartStream) {
        guard let id = plexStream.id else { return nil }
        self.init(
            id: id,
            sourceIndex: plexStream.index,
            codec: plexStream.codec,
            title: plexStream.title,
            displayTitle: plexStream.displayTitle,
            language: plexStream.language,
            isDefault: plexStream.selected == true,
            isForced: plexStream.forced == true,
            isHearingImpaired: plexStream.hearingImpaired == true,
        )
    }
}

nonisolated struct PlexPart: Codable, Equatable {
    let id: Int
    let key: String
    let file: String?
    let size: Int64?
    let container: String?
    let duration: Int?
    let optimizedForStreaming: Bool?
    let has64bitOffsets: Bool?
    let hasThumbnail: Bool?
    let indexes: String?
    let packetLength: Int?
    let failureBIFResultCode: Int?
    let failureBIFRetryCount: Int?
    let exists: Bool?
    let accessible: Bool?
    let stream: [PlexPartStream]?

    private enum CodingKeys: String, CodingKey {
        case id, key, file, size, container, duration, optimizedForStreaming, has64bitOffsets, hasThumbnail, indexes
        case packetLength, failureBIFResultCode, failureBIFRetryCount, exists, accessible
        case stream = "Stream"
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        guard let decodedID = container.decodePlexIntIfPresent(forKey: .id) else {
            throw DecodingError.keyNotFound(
                CodingKeys.id,
                DecodingError.Context(codingPath: decoder.codingPath, debugDescription: "Missing Plex part id."),
            )
        }
        guard let decodedKey = container.decodePlexStringIfPresent(forKey: .key) else {
            throw DecodingError.keyNotFound(
                CodingKeys.key,
                DecodingError.Context(codingPath: decoder.codingPath, debugDescription: "Missing Plex part key."),
            )
        }
        id = decodedID
        key = decodedKey
        file = container.decodePlexStringIfPresent(forKey: .file)
        size = container.decodePlexInt64IfPresent(forKey: .size)
        self.container = container.decodePlexStringIfPresent(forKey: .container)
        duration = container.decodePlexIntIfPresent(forKey: .duration)
        optimizedForStreaming = container.decodePlexBoolIfPresent(forKey: .optimizedForStreaming)
        has64bitOffsets = container.decodePlexBoolIfPresent(forKey: .has64bitOffsets)
        hasThumbnail = container.decodePlexBoolIfPresent(forKey: .hasThumbnail)
        indexes = container.decodePlexStringIfPresent(forKey: .indexes)
        packetLength = container.decodePlexIntIfPresent(forKey: .packetLength)
        failureBIFResultCode = container.decodePlexIntIfPresent(forKey: .failureBIFResultCode)
        failureBIFRetryCount = container.decodePlexIntIfPresent(forKey: .failureBIFRetryCount)
        exists = container.decodePlexBoolIfPresent(forKey: .exists)
        accessible = container.decodePlexBoolIfPresent(forKey: .accessible)
        stream = try? container.decodeIfPresent([PlexPartStream].self, forKey: .stream)
    }
}

nonisolated struct PlexSubtitleSearchResponse: Decodable {
    let mediaContainer: MediaContainer

    struct MediaContainer: Decodable {
        let size: Int?
        let streams: [PlexSubtitleSearchResult]?

        private enum CodingKeys: String, CodingKey {
            case size
            case streams = "Stream"
        }

        init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            size = container.decodePlexIntIfPresent(forKey: .size)
            streams = try container.decodeLossyArrayIfPresent(PlexSubtitleSearchResult.self, forKey: .streams)
        }
    }

    private enum CodingKeys: String, CodingKey {
        case mediaContainer = "MediaContainer"
    }
}

nonisolated struct PlexSubtitleSearchResult: Decodable, Hashable, Identifiable, Sendable {
    let id: Int
    let key: String
    let codec: String
    let language: String?
    let languageTag: String?
    let languageCode: String?
    let format: String?
    let providerTitle: String?
    let score: Double?
    let sourceKey: String?
    let title: String?
    let displayTitle: String
    let extendedDisplayTitle: String?
    let forced: Bool?
    let hearingImpaired: Bool?

    private enum CodingKeys: String, CodingKey {
        case id, key, codec, language, languageTag, languageCode, format, providerTitle, score, sourceKey, title
        case displayTitle, extendedDisplayTitle, forced, hearingImpaired
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        guard let id = container.decodePlexIntIfPresent(forKey: .id) else {
            throw DecodingError.keyNotFound(
                CodingKeys.id,
                .init(codingPath: container.codingPath, debugDescription: "Missing subtitle result id."),
            )
        }
        self.id = id
        key = try container.decode(String.self, forKey: .key)
        codec = try container.decode(String.self, forKey: .codec)
        language = container.decodePlexStringIfPresent(forKey: .language)
        languageTag = container.decodePlexStringIfPresent(forKey: .languageTag)
        languageCode = container.decodePlexStringIfPresent(forKey: .languageCode)
        format = container.decodePlexStringIfPresent(forKey: .format)
        providerTitle = container.decodePlexStringIfPresent(forKey: .providerTitle)
        score = container.decodePlexDoubleIfPresent(forKey: .score)
        sourceKey = container.decodePlexStringIfPresent(forKey: .sourceKey)
        title = container.decodePlexStringIfPresent(forKey: .title)
        extendedDisplayTitle = container.decodePlexStringIfPresent(forKey: .extendedDisplayTitle)
        displayTitle = container.decodePlexStringIfPresent(forKey: .displayTitle)
            ?? extendedDisplayTitle ?? title ?? codec.uppercased()
        forced = container.decodePlexBoolIfPresent(forKey: .forced)
        hearingImpaired = container.decodePlexBoolIfPresent(forKey: .hearingImpaired)
    }
}

nonisolated struct PlexMedia: Codable, Equatable {
    let id: Int
    let title: String?
    let container: String?
    let videoResolution: String?
    let bitrate: Int?
    let duration: Int?
    let width: Int?
    let height: Int?
    let aspectRatio: Double?
    let videoCodec: String?
    let videoProfile: String?
    let videoFrameRate: String?
    let audioCodec: String?
    let audioProfile: String?
    let audioChannels: Int?
    let optimizedForStreaming: Bool?
    let has64bitOffsets: Bool?
    let proxyType: Int?
    let target: String?
    let deletedAt: Int?
    let displayOffset: Int?
    let parts: [PlexPart]

    private enum CodingKeys: String, CodingKey {
        case id, title, container, videoResolution, bitrate, duration, width, height, aspectRatio, videoCodec
        case videoProfile, videoFrameRate, audioCodec, audioProfile, audioChannels, optimizedForStreaming
        case has64bitOffsets, proxyType, target, deletedAt, displayOffset
        case parts = "Part"
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        guard let decodedID = container.decodePlexIntIfPresent(forKey: .id) else {
            throw DecodingError.keyNotFound(
                CodingKeys.id,
                DecodingError.Context(codingPath: decoder.codingPath, debugDescription: "Missing Plex media id."),
            )
        }
        id = decodedID
        title = container.decodePlexStringIfPresent(forKey: .title)
        self.container = container.decodePlexStringIfPresent(forKey: .container)
        videoResolution = container.decodePlexStringIfPresent(forKey: .videoResolution)
        bitrate = container.decodePlexIntIfPresent(forKey: .bitrate)
        duration = container.decodePlexIntIfPresent(forKey: .duration)
        width = container.decodePlexIntIfPresent(forKey: .width)
        height = container.decodePlexIntIfPresent(forKey: .height)
        aspectRatio = container.decodePlexDoubleIfPresent(forKey: .aspectRatio)
        videoCodec = container.decodePlexStringIfPresent(forKey: .videoCodec)
        videoProfile = container.decodePlexStringIfPresent(forKey: .videoProfile)
        videoFrameRate = container.decodePlexStringIfPresent(forKey: .videoFrameRate)
        audioCodec = container.decodePlexStringIfPresent(forKey: .audioCodec)
        audioProfile = container.decodePlexStringIfPresent(forKey: .audioProfile)
        audioChannels = container.decodePlexIntIfPresent(forKey: .audioChannels)
        optimizedForStreaming = container.decodePlexBoolIfPresent(forKey: .optimizedForStreaming)
        has64bitOffsets = container.decodePlexBoolIfPresent(forKey: .has64bitOffsets)
        proxyType = container.decodePlexIntIfPresent(forKey: .proxyType)
        target = container.decodePlexStringIfPresent(forKey: .target)
        deletedAt = container.decodePlexIntIfPresent(forKey: .deletedAt)
        displayOffset = container.decodePlexIntIfPresent(forKey: .displayOffset)
        parts = (try? container.decodeIfPresent([PlexPart].self, forKey: .parts)) ?? []
    }
}

nonisolated struct PlexItem: Codable, Equatable {
    // Base fields
    let ratingKey: String
    let key: String
    let guid: String
    let librarySectionID: Int?
    let librarySectionTitle: String?
    let type: PlexItemType
    let title: String
    let editionTitle: String?
    let summary: String?
    let thumb: String?
    let art: String?
    let theme: String?
    let year: Int?
    let viewOffset: Int?
    let lastViewedAt: Int?
    let addedAt: Int?
    let viewCount: Int?
    let originallyAvailableAt: String?
    let duration: Int?
    let audienceRating: Double?
    let audienceRatingImage: String?
    let contentRating: String?
    let contentRatingAge: Int?
    let tagline: String?
    let ultraBlurColors: ArtworkCornerColors?
    let images: [PlexImage]?
    var guids: [PlexGuid]?
    let genres: [PlexTag]?
    let countries: [PlexTag]?
    let directors: [PlexTagPerson]?
    let writers: [PlexTagPerson]?
    let roles: [PlexTagPerson]?
    let ratings: [PlexRating]?
    let media: [PlexMedia]?
    let markers: [PlexMarker]?
    let chapters: [PlexChapter]?

    // Movie
    let slug: String?
    let studio: String?
    let rating: Double?
    let chapterSource: String?
    let primaryExtraKey: String?
    let ratingImage: String?
    /// The user's own rating, 1 to 10.
    let userRating: Double?

    // Show
    let index: Int?
    let leafCount: Int?
    let viewedLeafCount: Int?
    let childCount: Int?

    // Season
    let parentRatingKey: String?
    let parentGuid: String?
    let parentSlug: String?
    let parentStudio: String?
    let parentKey: String?
    let parentTitle: String?
    let parentThumb: String?
    let parentTheme: String?
    let parentYear: Int?
    let parentIndex: Int?

    // Episode
    let grandparentRatingKey: String?
    let grandparentGuid: String?
    let grandparentSlug: String?
    let titleSort: String?
    let grandparentKey: String?
    let grandparentTitle: String?
    let originalTitle: String?
    let grandparentThumb: String?
    let grandparentArt: String?
    let grandparentTheme: String?

    let onDeck: PlexOnDeck?

    /// Queue item
    let playQueueItemID: Int?

    // Collection
    let subtype: PlexItemType?
    let minYear: PlexLenient<String>?
    let maxYear: PlexLenient<String>?

    // Playlist
    let composite: String?
    let playlistType: String?
    let smart: PlexLenient<Bool>?
    /// Position of the item in the playlist it was listed from.
    let playlistItemID: Int?

    private enum CodingKeys: String, CodingKey {
        case ratingKey, key, guid, librarySectionID, librarySectionTitle, type, title, editionTitle, summary, thumb,
             art, theme, year, viewOffset, lastViewedAt, addedAt, viewCount
        case originallyAvailableAt, duration, audienceRating, audienceRatingImage, contentRating
        case contentRatingAge, tagline, slug, studio, rating, chapterSource, primaryExtraKey, ratingImage, userRating
        case index, leafCount, viewedLeafCount, childCount
        case parentRatingKey, parentGuid, parentSlug, parentStudio, parentKey, parentTitle, parentThumb, parentYear
        case parentIndex, parentTheme
        case grandparentRatingKey, grandparentGuid, grandparentSlug, titleSort, grandparentKey, grandparentTitle
        case originalTitle, grandparentThumb, grandparentArt, grandparentTheme
        case ultraBlurColors = "UltraBlurColors"
        case images = "Image"
        case guids = "Guid"
        case genres = "Genre"
        case countries = "Country"
        case directors = "Director"
        case writers = "Writer"
        case roles = "Role"
        case ratings = "Rating"
        case media = "Media"
        case markers = "Marker"
        case chapters = "Chapter"
        case onDeck = "OnDeck"
        case playQueueItemID
        case subtype, minYear, maxYear, composite, playlistType, smart, playlistItemID
    }
}

/// Servers that mimic Plex send partial or differently typed metadata; only the keys that identify the item are
/// required, so one odd field doesn't drop the item, and a missing `ratingKey` still tells it apart from a folder.
nonisolated extension PlexItem {
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        guard let ratingKey = container.decodePlexStringIfPresent(forKey: .ratingKey), !ratingKey.isEmpty else {
            throw DecodingError.keyNotFound(
                CodingKeys.ratingKey,
                .init(codingPath: container.codingPath, debugDescription: "Missing Plex ratingKey."),
            )
        }
        self.ratingKey = ratingKey
        key = try container.decode(String.self, forKey: .key)
        // Plex itself gives unmatched personal media a `local://` guid, which the app already treats as unmatched.
        guid = container.decodePlexStringIfPresent(forKey: .guid).flatMap { $0.isEmpty ? nil : $0 }
            ?? "local://\(ratingKey)"
        librarySectionID = container.decodePlexIntIfPresent(forKey: .librarySectionID)
        librarySectionTitle = container.decodePlexStringIfPresent(forKey: .librarySectionTitle)
        type = (try? container.decodeIfPresent(PlexItemType.self, forKey: .type)) ?? .unknown
        title = container.decodePlexStringIfPresent(forKey: .title) ?? ""
        editionTitle = container.decodePlexStringIfPresent(forKey: .editionTitle)
        summary = container.decodePlexStringIfPresent(forKey: .summary)
        thumb = container.decodePlexStringIfPresent(forKey: .thumb)
        art = container.decodePlexStringIfPresent(forKey: .art)
        theme = container.decodePlexStringIfPresent(forKey: .theme)
        year = container.decodePlexIntIfPresent(forKey: .year)
        viewOffset = container.decodePlexIntIfPresent(forKey: .viewOffset)
        lastViewedAt = container.decodePlexIntIfPresent(forKey: .lastViewedAt)
        addedAt = container.decodePlexIntIfPresent(forKey: .addedAt)
        viewCount = container.decodePlexIntIfPresent(forKey: .viewCount)
        originallyAvailableAt = container.decodePlexStringIfPresent(forKey: .originallyAvailableAt)
        duration = container.decodePlexIntIfPresent(forKey: .duration)
        audienceRating = container.decodePlexDoubleIfPresent(forKey: .audienceRating)
        audienceRatingImage = container.decodePlexStringIfPresent(forKey: .audienceRatingImage)
        contentRating = container.decodePlexStringIfPresent(forKey: .contentRating)
        contentRatingAge = container.decodePlexIntIfPresent(forKey: .contentRatingAge)
        tagline = container.decodePlexStringIfPresent(forKey: .tagline)
        ultraBlurColors = try? container.decodeIfPresent(ArtworkCornerColors.self, forKey: .ultraBlurColors)
        images = container.decodeCompactArrayIfPresent(PlexImage.self, forKey: .images)
        guids = container.decodeCompactArrayIfPresent(PlexGuid.self, forKey: .guids)
        genres = container.decodeCompactArrayIfPresent(PlexTag.self, forKey: .genres)
        countries = container.decodeCompactArrayIfPresent(PlexTag.self, forKey: .countries)
        directors = container.decodeCompactArrayIfPresent(PlexTagPerson.self, forKey: .directors)
        writers = container.decodeCompactArrayIfPresent(PlexTagPerson.self, forKey: .writers)
        roles = container.decodeCompactArrayIfPresent(PlexTagPerson.self, forKey: .roles)
        ratings = container.decodeCompactArrayIfPresent(PlexRating.self, forKey: .ratings)
        media = container.decodeCompactArrayIfPresent(PlexMedia.self, forKey: .media)
        markers = container.decodeCompactArrayIfPresent(PlexMarker.self, forKey: .markers)
        chapters = container.decodeCompactArrayIfPresent(PlexChapter.self, forKey: .chapters)

        slug = container.decodePlexStringIfPresent(forKey: .slug)
        studio = container.decodePlexStringIfPresent(forKey: .studio)
        rating = container.decodePlexDoubleIfPresent(forKey: .rating)
        chapterSource = container.decodePlexStringIfPresent(forKey: .chapterSource)
        primaryExtraKey = container.decodePlexStringIfPresent(forKey: .primaryExtraKey)
        ratingImage = container.decodePlexStringIfPresent(forKey: .ratingImage)
        userRating = container.decodePlexDoubleIfPresent(forKey: .userRating)

        index = container.decodePlexIntIfPresent(forKey: .index)
        leafCount = container.decodePlexIntIfPresent(forKey: .leafCount)
        viewedLeafCount = container.decodePlexIntIfPresent(forKey: .viewedLeafCount)
        childCount = container.decodePlexIntIfPresent(forKey: .childCount)

        parentRatingKey = container.decodePlexStringIfPresent(forKey: .parentRatingKey)
        parentGuid = container.decodePlexStringIfPresent(forKey: .parentGuid)
        parentSlug = container.decodePlexStringIfPresent(forKey: .parentSlug)
        parentStudio = container.decodePlexStringIfPresent(forKey: .parentStudio)
        parentKey = container.decodePlexStringIfPresent(forKey: .parentKey)
        parentTitle = container.decodePlexStringIfPresent(forKey: .parentTitle)
        parentThumb = container.decodePlexStringIfPresent(forKey: .parentThumb)
        parentTheme = container.decodePlexStringIfPresent(forKey: .parentTheme)
        parentYear = container.decodePlexIntIfPresent(forKey: .parentYear)
        parentIndex = container.decodePlexIntIfPresent(forKey: .parentIndex)

        grandparentRatingKey = container.decodePlexStringIfPresent(forKey: .grandparentRatingKey)
        grandparentGuid = container.decodePlexStringIfPresent(forKey: .grandparentGuid)
        grandparentSlug = container.decodePlexStringIfPresent(forKey: .grandparentSlug)
        titleSort = container.decodePlexStringIfPresent(forKey: .titleSort)
        grandparentKey = container.decodePlexStringIfPresent(forKey: .grandparentKey)
        grandparentTitle = container.decodePlexStringIfPresent(forKey: .grandparentTitle)
        originalTitle = container.decodePlexStringIfPresent(forKey: .originalTitle)
        grandparentThumb = container.decodePlexStringIfPresent(forKey: .grandparentThumb)
        grandparentArt = container.decodePlexStringIfPresent(forKey: .grandparentArt)
        grandparentTheme = container.decodePlexStringIfPresent(forKey: .grandparentTheme)

        onDeck = try? container.decodeIfPresent(PlexOnDeck.self, forKey: .onDeck)
        playQueueItemID = container.decodePlexIntIfPresent(forKey: .playQueueItemID)

        subtype = try? container.decodeIfPresent(PlexItemType.self, forKey: .subtype)
        minYear = try? container.decodeIfPresent(PlexLenient<String>.self, forKey: .minYear)
        maxYear = try? container.decodeIfPresent(PlexLenient<String>.self, forKey: .maxYear)

        composite = container.decodePlexStringIfPresent(forKey: .composite)
        playlistType = container.decodePlexStringIfPresent(forKey: .playlistType)
        smart = try? container.decodeIfPresent(PlexLenient<Bool>.self, forKey: .smart)
        playlistItemID = container.decodePlexIntIfPresent(forKey: .playlistItemID)
    }
}

nonisolated struct PlexHubMediaContainer: Codable, Equatable {
    struct MediaContainer: Codable, Equatable {
        let size: Int?
        let hub: [PlexHub]?

        private enum CodingKeys: String, CodingKey {
            case size
            case hub = "Hub"
        }

        init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            size = container.decodePlexIntIfPresent(forKey: .size)
            hub = try container.decodeLossyArrayIfPresent(PlexHub.self, forKey: .hub)
        }
    }

    let mediaContainer: MediaContainer

    private enum CodingKeys: String, CodingKey {
        case mediaContainer = "MediaContainer"
    }
}

final nonisolated class PlexOnDeck: Codable, Equatable, Sendable {
    let metadata: PlexItem?

    init(metadata: PlexItem?) {
        self.metadata = metadata
    }

    static func == (lhs: PlexOnDeck, rhs: PlexOnDeck) -> Bool {
        lhs.metadata == rhs.metadata
    }

    private enum CodingKeys: String, CodingKey {
        case metadata = "Metadata"
    }
}

nonisolated struct PlexItemMediaContainer: Codable, Equatable {
    struct MediaContainer: Codable, Equatable {
        let size: Int?
        let totalSize: Int?
        let metadata: [PlexItem]?
        let meta: PlexSectionItemMeta?

        private enum CodingKeys: String, CodingKey {
            case size
            case totalSize
            case metadata = "Metadata"
            case meta = "Meta"
        }
    }

    let mediaContainer: MediaContainer

    private enum CodingKeys: String, CodingKey {
        case mediaContainer = "MediaContainer"
    }
}

nonisolated extension PlexItemMediaContainer.MediaContainer {
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        size = try container.decodeIfPresent(Int.self, forKey: .size)
        totalSize = try container.decodeIfPresent(Int.self, forKey: .totalSize)
        metadata = try container.decodeLossyArrayIfPresent(PlexItem.self, forKey: .metadata)
        meta = try container.decodeIfPresent(PlexSectionItemMeta.self, forKey: .meta)
    }
}

nonisolated struct PlexPersonMediaContainer: Codable, Equatable {
    struct MediaContainer: Codable, Equatable {
        let size: Int?
        let directory: [PlexPersonDirectory]?

        private enum CodingKeys: String, CodingKey {
            case size
            case directory = "Directory"
        }
    }

    let mediaContainer: MediaContainer

    private enum CodingKeys: String, CodingKey {
        case mediaContainer = "MediaContainer"
    }
}

nonisolated struct PlexBrowseMediaContainer: Codable, Equatable {
    struct MediaContainer: Codable, Equatable {
        let size: Int?
        let totalSize: Int?
        let metadata: [PlexBrowseMetadata]?
        let meta: PlexSectionItemMeta?

        private enum CodingKeys: String, CodingKey {
            case size
            case totalSize
            case metadata = "Metadata"
            case meta = "Meta"
        }
    }

    let mediaContainer: MediaContainer

    private enum CodingKeys: String, CodingKey {
        case mediaContainer = "MediaContainer"
    }
}

nonisolated extension PlexBrowseMediaContainer.MediaContainer {
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        size = try container.decodeIfPresent(Int.self, forKey: .size)
        totalSize = try container.decodeIfPresent(Int.self, forKey: .totalSize)
        metadata = try container.decodeLossyArrayIfPresent(PlexBrowseMetadata.self, forKey: .metadata)
        meta = try container.decodeIfPresent(PlexSectionItemMeta.self, forKey: .meta)
    }
}

nonisolated enum PlexBrowseMetadata: Codable, Equatable {
    case item(PlexItem)
    case folder(PlexFolderItem)

    init(from decoder: Decoder) throws {
        if let item = try? PlexItem(from: decoder) {
            self = .item(item)
            return
        }
        if let folder = try? PlexFolderItem(from: decoder) {
            self = .folder(folder)
            return
        }
        throw DecodingError.typeMismatch(
            PlexBrowseMetadata.self,
            DecodingError.Context(
                codingPath: decoder.codingPath,
                debugDescription: "Unsupported Plex browse metadata payload.",
            ),
        )
    }

    func encode(to encoder: Encoder) throws {
        switch self {
        case let .item(item):
            try item.encode(to: encoder)
        case let .folder(folder):
            try folder.encode(to: encoder)
        }
    }
}

nonisolated struct PlexFolderItem: Codable, Equatable {
    let key: String
    let title: String
}

nonisolated struct PlexFilterMediaContainer: Codable, Equatable {
    struct MediaContainer: Codable, Equatable {
        let size: Int?
        let directory: [PlexFilterDirectory]?

        private enum CodingKeys: String, CodingKey {
            case size
            case directory = "Directory"
        }
    }

    let mediaContainer: MediaContainer

    private enum CodingKeys: String, CodingKey {
        case mediaContainer = "MediaContainer"
    }
}

nonisolated struct PlexFilterDirectory: Codable, Equatable {
    let fastKey: String?
    let key: String
    let title: String
    let type: String?
}

nonisolated struct PlexSearchResult: Codable, Equatable {
    let score: Double?
    let metadata: PlexItem?

    private enum CodingKeys: String, CodingKey {
        case score
        case metadata = "Metadata"
    }
}

nonisolated struct PlexSearchMediaContainer: Codable, Equatable {
    struct MediaContainer: Codable, Equatable {
        let size: Int?
        let searchResult: [PlexSearchResult]?

        private enum CodingKeys: String, CodingKey {
            case size
            case searchResult = "SearchResult"
        }
    }

    let mediaContainer: MediaContainer

    private enum CodingKeys: String, CodingKey {
        case mediaContainer = "MediaContainer"
    }
}

nonisolated struct PlexSectionMediaContainer: Codable, Equatable {
    struct MediaContainer: Codable, Equatable {
        let size: Int?
        let directory: [PlexSection]?

        private enum CodingKeys: String, CodingKey {
            case size
            case directory = "Directory"
        }
    }

    let mediaContainer: MediaContainer

    private enum CodingKeys: String, CodingKey {
        case mediaContainer = "MediaContainer"
    }
}

nonisolated struct PlexFirstCharacterMediaContainer: Codable, Equatable {
    struct MediaContainer: Codable, Equatable {
        let size: Int?
        let directory: [PlexFirstCharacterDirectory]?

        private enum CodingKeys: String, CodingKey {
            case size
            case directory = "Directory"
        }
    }

    let mediaContainer: MediaContainer

    private enum CodingKeys: String, CodingKey {
        case mediaContainer = "MediaContainer"
    }
}

nonisolated struct PlexFirstCharacterDirectory: Codable, Equatable {
    let size: Int?
    let key: String?
    let title: String?
}
