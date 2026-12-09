import Foundation

enum DownloadStatus: String, Codable, Hashable {
    case queued
    case preparing
    case downloading
    case paused
    case completed
    case failed

    var isActive: Bool {
        switch self {
        case .queued, .preparing, .downloading:
            true
        case .paused, .completed, .failed:
            false
        }
    }

    var isUnfinished: Bool {
        isActive || self == .paused
    }
}

struct DownloadedSubtitleFile: Codable, Hashable {
    var fileName: String
    var title: String?
    var language: String?
    var codec: String?
    var isForced: Bool
    var isHearingImpaired: Bool
}

/// One file of a version split across files. Each one is downloaded in turn, with its own subtitle files.
struct DownloadedVideoPart: Codable, Hashable {
    var duration: TimeInterval
    /// Nil until the file is downloaded.
    var fileName: String?
    var fileSize: Int64?
    var subtitleFiles: [DownloadedSubtitleFile] = []
}

struct DownloadedMediaMetadata: Codable, Hashable {
    var identity: MediaIdentity?
    var itemID: String
    var guid: String
    var type: MediaKind
    var title: String
    var summary: String?
    var genres: [String]
    var year: Int?
    var duration: TimeInterval?
    var viewCount: Int?
    var contentRating: String?
    var studio: String?
    var tagline: String?
    var parentRatingKey: String?
    var grandparentRatingKey: String?
    var grandparentTitle: String?
    var parentTitle: String?
    var parentIndex: Int?
    var index: Int?
    var posterFileName: String?
    var videoFileName: String
    var fileSize: Int64?
    var requestedQuality: TranscodeQualityPreset
    var effectiveQuality: TranscodeQualityPreset
    var audioTitle: String?
    var subtitleTitle: String?
    var subtitleFiles: [DownloadedSubtitleFile]
    /// Empty for a single file, which `videoFileName` and `subtitleFiles` describe.
    var videoParts: [DownloadedVideoPart] = []
    var versionID: String?
    /// Only set when the item had several versions, so a mismatched episode stays visible in the list.
    var versionLabel: String?
    var createdAt: Date

    init(
        identity: MediaIdentity,
        guid: String,
        type: MediaKind,
        title: String,
        summary: String?,
        genres: [String],
        year: Int?,
        duration: TimeInterval?,
        viewCount: Int?,
        contentRating: String?,
        studio: String?,
        tagline: String?,
        parentRatingKey: String?,
        grandparentRatingKey: String?,
        grandparentTitle: String?,
        parentTitle: String?,
        parentIndex: Int?,
        index: Int?,
        posterFileName: String?,
        videoFileName: String,
        fileSize: Int64?,
        requestedQuality: TranscodeQualityPreset,
        effectiveQuality: TranscodeQualityPreset,
        audioTitle: String?,
        subtitleTitle: String?,
        versionID: String? = nil,
        versionLabel: String? = nil,
        createdAt: Date,
    ) {
        self.identity = identity
        itemID = identity.itemID
        self.guid = guid
        self.type = type
        self.title = title
        self.summary = summary
        self.genres = genres
        self.year = year
        self.duration = duration
        self.viewCount = viewCount
        self.contentRating = contentRating
        self.studio = studio
        self.tagline = tagline
        self.parentRatingKey = parentRatingKey
        self.grandparentRatingKey = grandparentRatingKey
        self.grandparentTitle = grandparentTitle
        self.parentTitle = parentTitle
        self.parentIndex = parentIndex
        self.index = index
        self.posterFileName = posterFileName
        self.videoFileName = videoFileName
        self.fileSize = fileSize
        self.requestedQuality = requestedQuality
        self.effectiveQuality = effectiveQuality
        self.audioTitle = audioTitle
        self.subtitleTitle = subtitleTitle
        subtitleFiles = []
        self.versionID = versionID
        self.versionLabel = versionLabel
        self.createdAt = createdAt
    }

    private enum CodingKeys: String, CodingKey {
        case identity
        case itemID
        case provider
        case serverIdentifier
        case ratingKey
        case guid
        case type
        case title
        case summary
        case genres
        case year
        case duration
        case viewCount
        case contentRating
        case studio
        case tagline
        case parentRatingKey
        case grandparentRatingKey
        case grandparentTitle
        case parentTitle
        case parentIndex
        case index
        case posterFileName
        case videoFileName
        case fileSize
        case requestedQuality
        case effectiveQuality
        case audioTitle
        case subtitleTitle
        case subtitleFiles
        case subtitleFileName
        case subtitleLanguage
        case subtitleCodec
        case subtitleIsForced
        case videoParts
        case versionID
        case versionLabel
        case createdAt
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        itemID = try container.decodeIfPresent(String.self, forKey: .itemID)
            ?? container.decode(String.self, forKey: .ratingKey)

        if let decodedIdentity = try container.decodeIfPresent(MediaIdentity.self, forKey: .identity) {
            identity = decodedIdentity
            itemID = decodedIdentity.itemID
        } else if
            let provider = try container.decodeIfPresent(MediaProvider.self, forKey: .provider),
            let serverIdentifier = try container.decodeIfPresent(String.self, forKey: .serverIdentifier)
        {
            identity = MediaIdentity(
                server: ServerIdentity(provider: provider, id: serverIdentifier),
                itemID: itemID,
            )
        } else {
            identity = nil
        }

        guid = try container.decode(String.self, forKey: .guid)
        type = try container.decode(MediaKind.self, forKey: .type)
        title = try container.decode(String.self, forKey: .title)
        summary = try container.decodeIfPresent(String.self, forKey: .summary)
        genres = try container.decode([String].self, forKey: .genres)
        year = try container.decodeIfPresent(Int.self, forKey: .year)
        duration = try container.decodeIfPresent(TimeInterval.self, forKey: .duration)
        viewCount = try container.decodeIfPresent(Int.self, forKey: .viewCount)
        contentRating = try container.decodeIfPresent(String.self, forKey: .contentRating)
        studio = try container.decodeIfPresent(String.self, forKey: .studio)
        tagline = try container.decodeIfPresent(String.self, forKey: .tagline)
        parentRatingKey = try container.decodeIfPresent(String.self, forKey: .parentRatingKey)
        grandparentRatingKey = try container.decodeIfPresent(String.self, forKey: .grandparentRatingKey)
        grandparentTitle = try container.decodeIfPresent(String.self, forKey: .grandparentTitle)
        parentTitle = try container.decodeIfPresent(String.self, forKey: .parentTitle)
        parentIndex = try container.decodeIfPresent(Int.self, forKey: .parentIndex)
        index = try container.decodeIfPresent(Int.self, forKey: .index)
        posterFileName = try container.decodeIfPresent(String.self, forKey: .posterFileName)
        videoFileName = try container.decode(String.self, forKey: .videoFileName)
        fileSize = try container.decodeIfPresent(Int64.self, forKey: .fileSize)
        requestedQuality = try container.decodeIfPresent(
            TranscodeQualityPreset.self,
            forKey: .requestedQuality,
        ) ?? .original
        effectiveQuality = try container.decodeIfPresent(
            TranscodeQualityPreset.self,
            forKey: .effectiveQuality,
        ) ?? requestedQuality
        audioTitle = try container.decodeIfPresent(String.self, forKey: .audioTitle)
        subtitleTitle = try container.decodeIfPresent(String.self, forKey: .subtitleTitle)
        if let files = try container.decodeIfPresent([DownloadedSubtitleFile].self, forKey: .subtitleFiles) {
            subtitleFiles = files
        } else if let legacyFileName = try container.decodeIfPresent(String.self, forKey: .subtitleFileName) {
            subtitleFiles = try [DownloadedSubtitleFile(
                fileName: legacyFileName,
                title: subtitleTitle,
                language: container.decodeIfPresent(String.self, forKey: .subtitleLanguage),
                codec: container.decodeIfPresent(String.self, forKey: .subtitleCodec),
                isForced: container.decodeIfPresent(Bool.self, forKey: .subtitleIsForced) ?? false,
                isHearingImpaired: false,
            )]
        } else {
            subtitleFiles = []
        }
        videoParts = try container.decodeIfPresent([DownloadedVideoPart].self, forKey: .videoParts) ?? []
        versionID = try container.decodeIfPresent(String.self, forKey: .versionID)
        versionLabel = try container.decodeIfPresent(String.self, forKey: .versionLabel)
        createdAt = try container.decode(Date.self, forKey: .createdAt)
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encodeIfPresent(identity, forKey: .identity)
        try container.encode(itemID, forKey: .itemID)
        try container.encode(guid, forKey: .guid)
        try container.encode(type, forKey: .type)
        try container.encode(title, forKey: .title)
        try container.encodeIfPresent(summary, forKey: .summary)
        try container.encode(genres, forKey: .genres)
        try container.encodeIfPresent(year, forKey: .year)
        try container.encodeIfPresent(duration, forKey: .duration)
        try container.encodeIfPresent(viewCount, forKey: .viewCount)
        try container.encodeIfPresent(contentRating, forKey: .contentRating)
        try container.encodeIfPresent(studio, forKey: .studio)
        try container.encodeIfPresent(tagline, forKey: .tagline)
        try container.encodeIfPresent(parentRatingKey, forKey: .parentRatingKey)
        try container.encodeIfPresent(grandparentRatingKey, forKey: .grandparentRatingKey)
        try container.encodeIfPresent(grandparentTitle, forKey: .grandparentTitle)
        try container.encodeIfPresent(parentTitle, forKey: .parentTitle)
        try container.encodeIfPresent(parentIndex, forKey: .parentIndex)
        try container.encodeIfPresent(index, forKey: .index)
        try container.encodeIfPresent(posterFileName, forKey: .posterFileName)
        try container.encode(videoFileName, forKey: .videoFileName)
        try container.encodeIfPresent(fileSize, forKey: .fileSize)
        try container.encode(requestedQuality, forKey: .requestedQuality)
        try container.encode(effectiveQuality, forKey: .effectiveQuality)
        try container.encodeIfPresent(audioTitle, forKey: .audioTitle)
        try container.encodeIfPresent(subtitleTitle, forKey: .subtitleTitle)
        try container.encode(subtitleFiles, forKey: .subtitleFiles)
        if !videoParts.isEmpty {
            try container.encode(videoParts, forKey: .videoParts)
        }
        try container.encodeIfPresent(versionID, forKey: .versionID)
        try container.encodeIfPresent(versionLabel, forKey: .versionLabel)
        try container.encode(createdAt, forKey: .createdAt)
    }

    var isMultipart: Bool {
        videoParts.count > 1
    }

    /// The part to download next, nil once every part is downloaded or for a single file.
    var pendingPartIndex: Int? {
        isMultipart ? videoParts.firstIndex { $0.fileName == nil } : nil
    }

    var subtitle: String? {
        switch type {
        case .episode:
            if let grandparentTitle, let parentIndex, let index {
                return "\(grandparentTitle) • S\(parentIndex)E\(index)"
            }
            return grandparentTitle ?? parentTitle
        case .movie:
            return year.map(String.init)
        case .season:
            return parentTitle
        case .series:
            return nil
        case .clip, .collection, .playlist, .folder, .unknown:
            return nil
        }
    }
}

struct DownloadItem: Codable, Identifiable, Hashable {
    var id: String
    var status: DownloadStatus
    var progress: Double
    var bytesWritten: Int64
    var totalBytes: Int64
    var taskIdentifier: Int?
    var remoteReference: MediaDownloadRemoteReference?
    var trackPreference: MediaTrackPreference?
    var allowsCellularAccess: Bool? = nil
    var errorMessage: String?
    var metadata: DownloadedMediaMetadata
    var ownerID: String? = nil
    var enrichmentState: DownloadEnrichmentState? = nil

    var identity: MediaIdentity? {
        metadata.identity
    }

    var itemID: String {
        metadata.itemID
    }

    var isPlayable: Bool {
        status == .completed
    }

    /// Progress over the whole item: the parts already downloaded count as done.
    func overallProgress(ofCurrentPart progress: Double) -> Double {
        guard metadata.isMultipart, let index = metadata.pendingPartIndex else { return progress }
        return (Double(index) + progress) / Double(metadata.videoParts.count)
    }

    /// Bytes of the parts already downloaded, added to the current transfer's.
    var downloadedPartsBytes: Int64 {
        metadata.videoParts.reduce(0) { $0 + ($1.fileName == nil ? 0 : $1.fileSize ?? 0) }
    }

    var createdAt: Date {
        metadata.createdAt
    }

    /// A failed download can be retried unless the same media was downloaded again since.
    func canRetry(among items: [DownloadItem]) -> Bool {
        guard status == .failed else { return false }
        return !items.contains { other in
            other.id != id && other.identity == identity && other.ownerID == ownerID && other.status != .failed
        }
    }
}

enum DownloadedFileValidation {
    /// The reason a finished transfer must not be kept as a video, or nil when it is usable.
    static func failureMessage(response: URLResponse?, fileSize: Int64) -> String? {
        if let response = response as? HTTPURLResponse, !(200 ..< 300).contains(response.statusCode) {
            return String(localized: "downloads.status.serverError \(response.statusCode)")
        }
        guard fileSize > 0 else { return String(localized: "downloads.status.failed") }
        return nil
    }
}

struct DownloadStorageSummary: Equatable {
    var totalBytes: Int64
    var usedBytes: Int64
    var availableBytes: Int64
    var downloadsBytes: Int64

    static let empty = DownloadStorageSummary(
        totalBytes: 0,
        usedBytes: 0,
        availableBytes: 0,
        downloadsBytes: 0,
    )
}
