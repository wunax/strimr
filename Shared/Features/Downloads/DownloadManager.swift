import AetherEngine
import Foundation
import Network
import Observation

@MainActor
@Observable
final class DownloadManager: NSObject, URLSessionDownloadDelegate {
    static let backgroundSessionIdentifier = "strimr.downloads.background"
    weak static var shared: DownloadManager?

    private(set) var items: [DownloadItem] = []
    private(set) var isOnWiFi: Bool?
    private(set) var storageSummary: DownloadStorageSummary = .empty
    private(set) var lastErrorMessage: String?
    private(set) var activeOwnerIDs: Set<String> = []
    private var speedByTaskIdentifier: [Int: Int64] = [:]

    @ObservationIgnored private let settingsManager: SettingsManager
    @ObservationIgnored private let monitor = NWPathMonitor()
    @ObservationIgnored private let monitorQueue = DispatchQueue(label: "strimr.downloads.network-monitor")
    @ObservationIgnored private var backgroundEventsCompletionHandler: (() -> Void)?
    @ObservationIgnored private var progressByTaskIdentifier: [Int: Double] = [:]
    @ObservationIgnored private var freshTaskIdentifiers: Set<Int> = []
    @ObservationIgnored private var unknownLengthReportTimes: [Int: ContinuousClock.Instant] = [:]
    @ObservationIgnored private var speedMeters: [Int: DownloadSpeedMeter] = [:]
    @ObservationIgnored private var speedExpirations: [Int: Task<Void, Never>] = [:]
    @ObservationIgnored private var isLoadingPersistedState = false
    @ObservationIgnored private var ignoredCompletionIDs: Set<String> = []
    @ObservationIgnored private var servicesByServer: [ServerIdentity: MediaServices] = [:]
    @ObservationIgnored private var preparationTasks: [String: Task<Void, Never>] = [:]
    /// Pausing tears the transfer down in the background; resuming waits for it so the two never overlap.
    @ObservationIgnored private var pauseTeardowns: [String: Task<Void, Never>] = [:]
    @ObservationIgnored private var pendingRequestsByItemID: [String: URLRequest] = [:]
    @ObservationIgnored private var sidecarsByItemID: [String: [MediaDownloadSidecar]] = [:]
    @ObservationIgnored private let downloadsDirectory: URL
    @ObservationIgnored private let indexFileURL: URL
    @ObservationIgnored private var backgroundSession: URLSession!
    @ObservationIgnored private let offlineStore: OfflineStore?
    @ObservationIgnored private var enrichmentTasks: [ServerIdentity: Task<Void, Never>] = [:]

    private static func buildBackgroundSession(delegate: URLSessionDownloadDelegate) -> URLSession {
        let configuration = URLSessionConfiguration.background(
            withIdentifier: Self.backgroundSessionIdentifier,
        )
        configuration.sessionSendsLaunchEvents = true
        configuration.waitsForConnectivity = true
        configuration.isDiscretionary = false
        configuration.allowsCellularAccess = true
        return URLSession(configuration: configuration, delegate: delegate, delegateQueue: nil)
    }

    private static func buildDownloadsDirectory() -> URL {
        let appSupport = FileManager.default.urls(
            for: .applicationSupportDirectory,
            in: .userDomainMask,
        ).first ?? URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
        return appSupport.appendingPathComponent("Downloads", isDirectory: true)
    }

    static func posterFileURL(downloadID: String) -> URL {
        buildDownloadsDirectory()
            .appendingPathComponent(downloadID, isDirectory: true)
            .appendingPathComponent("poster.jpg", isDirectory: false)
    }

    init(settingsManager: SettingsManager) {
        self.settingsManager = settingsManager
        downloadsDirectory = Self.buildDownloadsDirectory()
        indexFileURL = downloadsDirectory.appendingPathComponent("index.json")
        offlineStore = OfflineCoordinator.shared.store
        super.init()
        backgroundSession = Self.buildBackgroundSession(delegate: self)
        Self.shared = self
        configureStorage()
        loadPersistedState()
        startNetworkMonitoring()
        Task {
            await restoreRunningTasks()
        }
        refreshStorageSummary()
        OfflineCoordinator.shared.observeReachability { [weak self] server in
            self?.enrichDownloads(on: server, refreshingEnriched: true)
        }
    }

    /// Downloads belonging to the signed-in user(s); the rich app only ever shows these.
    var ownedItems: [DownloadItem] {
        items.filter(isOwnedByActiveUser)
    }

    /// Downloads of other profiles, accounts or signed-out users.
    var otherItems: [DownloadItem] {
        items.filter { !isOwnedByActiveUser($0) }
    }

    func isOwnedByActiveUser(_ item: DownloadItem) -> Bool {
        guard let ownerID = item.ownerID else { return false }
        return activeOwnerIDs.contains(ownerID)
    }

    var sortedItems: [DownloadItem] {
        sorted(items)
    }

    var sortedOwnedItems: [DownloadItem] {
        sorted(ownedItems)
    }

    var sortedOtherItems: [DownloadItem] {
        sorted(otherItems)
    }

    private func sorted(_ items: [DownloadItem]) -> [DownloadItem] {
        items.sorted { lhs, rhs in
            if lhs.status.isUnfinished != rhs.status.isUnfinished {
                return lhs.status.isUnfinished
            }
            return lhs.createdAt > rhs.createdAt
        }
    }

    var completedItems: [DownloadItem] {
        items.filter { $0.status == .completed }
    }

    var playableItems: [DownloadItem] {
        completedItems.filter { localVideoURL(for: $0) != nil }
    }

    var playableCount: Int {
        playableItems.count
    }

    func status(for identity: MediaIdentity) -> DownloadStatus? {
        latestItem(for: identity)?.status
    }

    func progress(for identity: MediaIdentity) -> Double? {
        latestItem(for: identity)?.progress
    }

    /// Bytes per second, nil until it is measured or when the transfer stalls.
    func speed(for item: DownloadItem) -> Int64? {
        guard item.status == .downloading, let taskIdentifier = item.taskIdentifier else { return nil }
        return speedByTaskIdentifier[taskIdentifier]
    }

    private func measureSpeed(ofTask taskIdentifier: Int, totalBytes: Int64, at instant: ContinuousClock.Instant) {
        guard let speed = speedMeters[taskIdentifier, default: DownloadSpeedMeter()]
            .record(totalBytes: totalBytes, at: instant)
        else { return }
        speedByTaskIdentifier[taskIdentifier] = speed
        // URLSession reports nothing while a transfer stalls, so the last speed has to expire on its own.
        speedExpirations[taskIdentifier]?.cancel()
        speedExpirations[taskIdentifier] = Task { [weak self] in
            try? await Task.sleep(for: DownloadSpeedMeter.window)
            guard !Task.isCancelled else { return }
            self?.stopMeasuringSpeed(ofTask: taskIdentifier)
        }
    }

    private func stopMeasuringSpeed(ofTask taskIdentifier: Int) {
        speedMeters[taskIdentifier] = nil
        speedByTaskIdentifier[taskIdentifier] = nil
        speedExpirations.removeValue(forKey: taskIdentifier)?.cancel()
    }

    func useCellularData(for item: DownloadItem) async {
        guard let initialIndex = items.firstIndex(where: { $0.id == item.id }),
              items[initialIndex].status == .downloading,
              let currentTaskIdentifier = items[initialIndex].taskIdentifier
        else { return }

        let tasks = await allTasks()
        // Paused or deleted meanwhile.
        guard let index = items.firstIndex(where: { $0.id == item.id }),
              items[index].taskIdentifier == currentTaskIdentifier
        else { return }
        guard let currentTask = tasks.first(where: { $0.taskIdentifier == currentTaskIdentifier }),
              var request = currentTask.originalRequest ?? currentTask.currentRequest
        else {
            let error = NSError(
                domain: "Strimr.DownloadManager",
                code: 1,
                userInfo: [NSLocalizedDescriptionKey: "Unable to allow cellular access for this download."],
            )
            handleDownloadError(error)
            return
        }

        request.allowsCellularAccess = true
        request.allowsConstrainedNetworkAccess = true
        request.allowsExpensiveNetworkAccess = true

        let replacementTask = backgroundSession.downloadTask(with: request)
        replacementTask.taskDescription = item.id
        freshTaskIdentifiers.remove(currentTaskIdentifier)
        unknownLengthReportTimes.removeValue(forKey: currentTaskIdentifier)
        stopMeasuringSpeed(ofTask: currentTaskIdentifier)
        freshTaskIdentifiers.insert(replacementTask.taskIdentifier)
        items[index].allowsCellularAccess = true
        items[index].progress = 0
        items[index].bytesWritten = 0
        items[index].totalBytes = 0
        items[index].taskIdentifier = replacementTask.taskIdentifier
        items[index].errorMessage = nil
        progressByTaskIdentifier.removeValue(forKey: currentTaskIdentifier)
        persistState()

        currentTask.cancel()
        replacementTask.resume()
    }

    func localVideoURL(for item: DownloadItem) -> URL? {
        guard item.status == .completed else { return nil }
        if item.metadata.isMultipart {
            return localVideoParts(for: item)?.first?.url
        }
        let folderURL = downloadsDirectory.appendingPathComponent(item.id, isDirectory: true)
        let fileURL = folderURL.appendingPathComponent(item.metadata.videoFileName, isDirectory: false)
        return FileManager.default.fileExists(atPath: fileURL.path) ? fileURL : nil
    }

    /// Every file of a downloaded version split across files, nil when one is missing or for a single file.
    func localVideoParts(for item: DownloadItem) -> [LocalPlaybackPart]? {
        guard item.status == .completed, item.metadata.isMultipart else { return nil }
        let folderURL = downloadsDirectory.appendingPathComponent(item.id, isDirectory: true)
        var parts: [LocalPlaybackPart] = []
        for part in item.metadata.videoParts {
            guard let fileName = part.fileName else { return nil }
            let url = folderURL.appendingPathComponent(fileName, isDirectory: false)
            guard FileManager.default.fileExists(atPath: url.path) else { return nil }
            parts.append(LocalPlaybackPart(
                url: url,
                duration: part.duration,
                externalSubtitles: localExternalSubtitles(part.subtitleFiles, in: folderURL),
            ))
        }
        return parts
    }

    func localPosterURL(for item: DownloadItem) -> URL? {
        guard let posterFileName = item.metadata.posterFileName else { return nil }
        let folderURL = downloadsDirectory.appendingPathComponent(item.id, isDirectory: true)
        let fileURL = folderURL.appendingPathComponent(posterFileName, isDirectory: false)
        return FileManager.default.fileExists(atPath: fileURL.path) ? fileURL : nil
    }

    func localExternalSubtitles(for item: DownloadItem) -> [ExternalSubtitleTrack] {
        let folderURL = downloadsDirectory.appendingPathComponent(item.id, isDirectory: true)
        let files = item.metadata.videoParts.first?.subtitleFiles ?? item.metadata.subtitleFiles
        return localExternalSubtitles(files, in: folderURL)
    }

    private func localExternalSubtitles(
        _ files: [DownloadedSubtitleFile],
        in folderURL: URL,
    ) -> [ExternalSubtitleTrack] {
        files.compactMap { file in
            let url = folderURL.appendingPathComponent(file.fileName, isDirectory: false)
            guard FileManager.default.fileExists(atPath: url.path) else { return nil }
            return ExternalSubtitleTrack(
                url: url,
                name: file.title,
                language: file.language,
                isForced: file.isForced,
                isHearingImpaired: file.isHearingImpaired,
                formatHint: file.codec,
            )
        }
    }

    func localMediaItem(for item: DownloadItem) -> MediaItem {
        let identity = item.identity ?? MediaIdentity(
            server: ServerIdentity(provider: .plex, id: "legacy-download:\(item.id)"),
            itemID: item.itemID,
        )
        return MediaItem(
            id: item.itemID,
            identity: identity,
            guid: item.metadata.guid,
            summary: item.metadata.summary,
            title: item.metadata.title,
            type: item.metadata.type,
            parentRatingKey: item.metadata.parentRatingKey,
            grandparentRatingKey: item.metadata.grandparentRatingKey,
            genres: item.metadata.genres,
            year: item.metadata.year,
            duration: item.metadata.duration,
            videoResolution: nil,
            rating: nil,
            ratings: [],
            contentRating: item.metadata.contentRating,
            studio: item.metadata.studio,
            tagline: item.metadata.tagline,
            thumbPath: localPosterURL(for: item) == nil ? nil : OfflineArtworkPath.downloadPoster(item.id),
            artPath: nil,
            artworkCornerColors: nil,
            viewOffset: nil,
            viewCount: item.metadata.viewCount,
            childCount: nil,
            leafCount: nil,
            viewedLeafCount: nil,
            grandparentTitle: item.metadata.grandparentTitle,
            parentTitle: item.metadata.parentTitle,
            parentIndex: item.metadata.parentIndex,
            index: item.metadata.index,
            grandparentThumbPath: nil,
            grandparentArtPath: nil,
            parentThumbPath: nil,
        )
    }

    /// Called whenever the session's services change: legacy downloads without owner on this server are attributed
    /// to the active user, and only this user's downloads are shown in the rich app.
    func activateSession(services: [MediaServices]) {
        activeOwnerIDs = Set(services.map(\.owner.id))
        for services in services {
            let owner = services.owner
            offlineStore?.register(owner: owner)
            adoptUnownedDownloads(for: owner)
            register(services: services)
            enrichDownloads(on: services.identity, refreshingEnriched: false)
        }
    }

    /// Enriches pending downloads of the active owner on `server` (legacy downloads, or ones queued offline) and,
    /// when coming back online, refreshes the pinned metadata of already enriched ones.
    private func enrichDownloads(on server: ServerIdentity, refreshingEnriched: Bool) {
        guard enrichmentTasks[server] == nil,
              let enrichment = OfflineCoordinator.shared.enrichment
        else { return }
        let candidates = ownedItems.filter { item in
            guard item.identity?.server == server else { return false }
            switch item.enrichmentState ?? .pending {
            case .pending:
                return true
            case .done:
                return refreshingEnriched
            case .orphaned:
                return false
            }
        }
        guard !candidates.isEmpty else { return }
        enrichmentTasks[server] = Task { [weak self] in
            defer { self?.enrichmentTasks[server] = nil }
            for candidate in candidates {
                guard !Task.isCancelled, let self,
                      let owner = owner(of: candidate),
                      let services = OfflineCoordinator.shared.reachableServices(for: owner)
                else { return }
                if candidate.enrichmentState == .done {
                    await enrichment.refresh(download: candidate, owner: owner, services: services)
                    continue
                }
                let state = await enrichment.enrich(download: candidate, owner: owner, services: services)
                guard let index = items.firstIndex(where: { $0.id == candidate.id }) else { continue }
                items[index].enrichmentState = state
                persistState()
            }
        }
    }

    private func enrichNewDownload(id: String, services: MediaServices) {
        guard let enrichment = OfflineCoordinator.shared.enrichment,
              let item = items.first(where: { $0.id == id })
        else { return }
        let owner = services.owner
        Task { [weak self] in
            let state = await enrichment.enrich(download: item, owner: owner, services: services)
            guard let self, let index = items.firstIndex(where: { $0.id == id }) else { return }
            items[index].enrichmentState = state
            persistState()
        }
    }

    private func adoptUnownedDownloads(for owner: MediaOwner) {
        guard let offlineStore else { return }
        let adopted = items.indices.filter { items[$0].ownerID == nil && items[$0].identity?.server == owner.server }
        guard !adopted.isEmpty else { return }
        _ = offlineStore.assignOwner(owner, toUnownedDownloadsOn: owner.server)
        for index in adopted {
            items[index].ownerID = owner.id
            // A minimal pinned media row lets the rich app show the download before it is enriched.
            let media = localMediaItem(for: items[index])
            offlineStore.store(media: [media], owner: owner)
            offlineStore.pin(itemIDs: [media.id], downloadID: items[index].id, owner: owner)
        }
        persistState()
    }

    func owner(of item: DownloadItem) -> MediaOwner? {
        item.ownerID.flatMap { offlineStore?.owner(id: $0) }
    }

    /// Media used to play a download: the enriched pinned item when available, else the minimal local metadata.
    func playbackMedia(for item: DownloadItem) -> MediaItem {
        if let owner = owner(of: item), let media = offlineStore?.media(id: item.itemID, owner: owner) {
            return media
        }
        return localMediaItem(for: item)
    }

    /// The item vanished from the server: its downloads stay playable with the metadata they already have.
    func markOrphaned(itemID: String, owner: MediaOwner) {
        var changed = false
        for index in items.indices where items[index].itemID == itemID && items[index].ownerID == owner.id {
            items[index].enrichmentState = .orphaned
            changed = true
        }
        if changed {
            persistState()
        }
    }

    func register(services: MediaServices) {
        servicesByServer[services.identity] = services
        for item in items where item.identity?.server == services.identity && item.status == .preparing {
            startPreparationPolling(for: item.id, services: services)
        }
        startNextQueuedTransfer(on: services.identity)
    }

    func enqueueItem(
        itemID: String,
        quality: TranscodeQualityPreset? = nil,
        tracks: MediaTrackPreference = .serverDefault,
        version: MediaVersionRequest = .automatic,
        services: MediaServices,
    ) async {
        register(services: services)
        do {
            let effectiveQuality = quality ?? settingsManager.downloads.qualityPreset
            let preparation = try await services.downloads.prepareDownload(
                itemID: itemID,
                quality: effectiveQuality,
                tracks: tracks,
                version: version,
                partIndex: 0,
            )
            try await enqueue(preparation, tracks: tracks, services: services)
        } catch {
            handleDownloadError(error)
        }
    }

    func enqueueItems(
        itemID: String,
        kind: MediaKind,
        quality: TranscodeQualityPreset? = nil,
        tracks: MediaTrackPreference = .serverDefault,
        version: MediaVersionRequest = .automatic,
        services: MediaServices,
    ) async {
        do {
            let media = try await services.downloads.downloadableItems(itemID: itemID, kind: kind)
            for item in media {
                guard !Task.isCancelled else { return }
                await enqueueItem(
                    itemID: item.id,
                    quality: quality,
                    tracks: tracks,
                    version: version,
                    services: services,
                )
            }
        } catch {
            handleDownloadError(error)
        }
    }

    private func enqueue(
        _ preparation: MediaDownloadPreparation,
        tracks: MediaTrackPreference,
        services: MediaServices,
    ) async throws {
        let mediaItem = preparation.media
        let owner = services.owner
        guard !isAlreadyScheduled(for: mediaItem.identity, ownerID: owner.id),
              mediaItem.kind == .movie || mediaItem.kind == .episode else { return }

        let id = UUID().uuidString
        let folderURL = downloadsDirectory.appendingPathComponent(id, isDirectory: true)
        try createDirectoryIfNeeded(at: folderURL)
        try setExcludedFromBackup(at: folderURL)

        let posterFileName = await downloadPosterIfAvailable(
            for: mediaItem,
            services: services,
            destinationFolder: folderURL,
        )
        var metadata = DownloadedMediaMetadata(
            identity: mediaItem.identity,
            guid: mediaItem.guid,
            type: mediaItem.type,
            title: mediaItem.title,
            summary: mediaItem.summary,
            genres: mediaItem.genres,
            year: mediaItem.year,
            duration: mediaItem.duration,
            viewCount: mediaItem.viewCount,
            contentRating: mediaItem.contentRating,
            studio: mediaItem.studio,
            tagline: mediaItem.tagline,
            parentRatingKey: mediaItem.parentRatingKey,
            grandparentRatingKey: mediaItem.grandparentRatingKey,
            grandparentTitle: mediaItem.grandparentTitle,
            parentTitle: mediaItem.parentTitle,
            parentIndex: mediaItem.parentIndex,
            index: mediaItem.index,
            posterFileName: posterFileName,
            videoFileName: "video",
            fileSize: nil,
            requestedQuality: preparation.requestedQuality,
            effectiveQuality: preparation.effectiveQuality,
            audioTitle: preparation.audioTitle,
            subtitleTitle: preparation.subtitleTitle,
            versionID: preparation.versionID,
            versionLabel: preparation.versionLabel,
            createdAt: Date(),
        )
        if preparation.partDurations.count > 1 {
            metadata.videoParts = preparation.partDurations.map { DownloadedVideoPart(duration: $0) }
        }
        let shouldQueue = preparation.remoteReference != nil && hasActiveTranscode(on: mediaItem.identity.server)
        let initialStatus: DownloadStatus = if shouldQueue {
            .queued
        } else if preparation.request == nil {
            .preparing
        } else {
            .downloading
        }
        items.append(DownloadItem(
            id: id,
            status: initialStatus,
            progress: 0,
            bytesWritten: 0,
            totalBytes: 0,
            taskIdentifier: nil,
            remoteReference: preparation.remoteReference,
            trackPreference: tracks,
            errorMessage: nil,
            metadata: metadata,
            ownerID: owner.id,
            enrichmentState: .pending,
        ))
        offlineStore?.register(owner: owner)
        sidecarsByItemID[id] = preparation.sidecars
        if shouldQueue, let request = preparation.request {
            pendingRequestsByItemID[id] = request
        }
        persistState()
        enrichNewDownload(id: id, services: services)
        if shouldQueue {
            return
        } else if let request = preparation.request {
            startTransfer(itemID: id, request: request)
        } else {
            startPreparationPolling(for: id, services: services)
        }
    }

    func delete(_ item: DownloadItem) async {
        let server = item.identity?.server
        preparationTasks.removeValue(forKey: item.id)?.cancel()
        pauseTeardowns[item.id] = nil
        if let taskIdentifier = item.taskIdentifier, item.status.isActive {
            ignoredCompletionIDs.insert(item.id)
            await cancelTask(with: taskIdentifier)
        }
        if let reference = item.remoteReference,
           let server = item.identity?.server,
           let services = servicesByServer[server]
        {
            await services.downloads.cancelDownloadPreparation(reference)
        }

        let folderURL = downloadsDirectory.appendingPathComponent(item.id, isDirectory: true)
        if FileManager.default.fileExists(atPath: folderURL.path) {
            try? FileManager.default.removeItem(at: folderURL)
        }

        items.removeAll { $0.id == item.id }
        offlineStore?.deleteDownload(id: item.id)
        progressByTaskIdentifier.removeValue(forKey: item.taskIdentifier ?? -1)
        freshTaskIdentifiers.remove(item.taskIdentifier ?? -1)
        unknownLengthReportTimes.removeValue(forKey: item.taskIdentifier ?? -1)
        stopMeasuringSpeed(ofTask: item.taskIdentifier ?? -1)
        sidecarsByItemID[item.id] = nil
        pendingRequestsByItemID[item.id] = nil
        persistState()
        refreshStorageSummary()
        if let server {
            startNextQueuedTransfer(on: server)
        }
    }

    func deleteDownloads(ownerID: String) async {
        for item in items where item.ownerID == ownerID {
            await delete(item)
        }
    }

    func deleteOtherDownloads() async {
        for item in otherItems {
            await delete(item)
        }
    }

    func setBackgroundEventsCompletionHandler(_ handler: @escaping () -> Void) {
        backgroundEventsCompletionHandler = handler
    }

    func canRetry(_ item: DownloadItem) -> Bool {
        guard let current = items.first(where: { $0.id == item.id }),
              isOwnedByActiveUser(current),
              let server = current.identity?.server,
              servicesByServer[server] != nil
        else { return false }
        return current.canRetry(among: items)
    }

    /// Resumes a failed direct download from its partial data when iOS kept some, else prepares it from scratch.
    func retry(_ item: DownloadItem) {
        guard canRetry(item), let index = items.firstIndex(where: { $0.id == item.id }) else { return }
        restart(itemAt: index)
    }

    func canPause(_ item: DownloadItem) -> Bool {
        guard let current = items.first(where: { $0.id == item.id }) else { return false }
        return isOwnedByActiveUser(current) && current.status.isActive
    }

    func canResume(_ item: DownloadItem) -> Bool {
        guard let current = items.first(where: { $0.id == item.id }),
              current.status == .paused,
              isOwnedByActiveUser(current),
              let server = current.identity?.server
        else { return false }
        return servicesByServer[server] != nil
    }

    var canPauseAll: Bool {
        ownedItems.contains(where: canPause)
    }

    var canResumeAll: Bool {
        ownedItems.contains(where: canResume)
    }

    /// A direct transfer keeps its partial data; a transcode is torn down on the server and starts over on resume.
    /// The status changes synchronously so callers can animate it; the transfer is torn down afterwards.
    func pause(_ item: DownloadItem) {
        guard canPause(item), let index = items.firstIndex(where: { $0.id == item.id }) else { return }
        let taskIdentifier = items[index].taskIdentifier
        let reference = items[index].remoteReference
        let server = items[index].identity?.server

        preparationTasks.removeValue(forKey: item.id)?.cancel()
        pendingRequestsByItemID[item.id] = nil
        // Cleared before cancelling so the completion callback no longer matches this item and does not fail it.
        items[index].taskIdentifier = nil
        items[index].status = .paused
        items[index].errorMessage = nil
        if reference != nil {
            items[index].remoteReference = nil
            items[index].progress = items[index].overallProgress(ofCurrentPart: 0)
            items[index].bytesWritten = items[index].downloadedPartsBytes
            items[index].totalBytes = items[index].downloadedPartsBytes
        }
        persistState()

        pauseTeardowns[item.id] = Task {
            await tearDownPausedTransfer(
                itemID: item.id,
                taskIdentifier: taskIdentifier,
                reference: reference,
                server: server,
            )
        }
    }

    private func tearDownPausedTransfer(
        itemID: String,
        taskIdentifier: Int?,
        reference: MediaDownloadRemoteReference?,
        server: ServerIdentity?,
    ) async {
        if let taskIdentifier {
            progressByTaskIdentifier.removeValue(forKey: taskIdentifier)
            freshTaskIdentifiers.remove(taskIdentifier)
            unknownLengthReportTimes.removeValue(forKey: taskIdentifier)
            stopMeasuringSpeed(ofTask: taskIdentifier)
            let task = await allTasks().first { $0.taskIdentifier == taskIdentifier }
            if reference == nil, let downloadTask = task as? URLSessionDownloadTask {
                let resumeData = await downloadTask.cancelByProducingResumeData()
                if items.contains(where: { $0.id == itemID }) {
                    writeResumeData(resumeData, itemID: itemID)
                }
            } else {
                task?.cancel()
            }
        }
        if let reference, let server, let services = servicesByServer[server] {
            await services.downloads.cancelDownloadPreparation(reference)
        }
        if let server {
            startNextQueuedTransfer(on: server)
        }
    }

    func resume(_ item: DownloadItem) {
        guard canResume(item), let index = items.firstIndex(where: { $0.id == item.id }) else { return }
        restart(itemAt: index)
    }

    func pauseAll() {
        for item in ownedItems where canPause(item) {
            pause(item)
        }
    }

    func resumeAll() {
        for item in ownedItems.sorted(by: { $0.createdAt < $1.createdAt }) where canResume(item) {
            resume(item)
        }
    }

    private func restart(itemAt index: Int) {
        let itemID = items[index].id
        guard let teardown = pauseTeardowns[itemID] else {
            performRestart(itemAt: index)
            return
        }
        // Queued meanwhile, but skipped by the queue until the teardown is done (see `startNextQueuedTransfer`).
        items[index].status = .queued
        items[index].errorMessage = nil
        persistState()
        Task {
            await teardown.value
            guard let index = items.firstIndex(where: { $0.id == itemID }),
                  items[index].status == .queued
            else { return }
            pauseTeardowns[itemID] = nil
            performRestart(itemAt: index)
        }
    }

    private func performRestart(itemAt index: Int) {
        let item = items[index]
        guard let server = item.identity?.server else { return }

        items[index].errorMessage = nil
        if let resumeData = takeResumeData(for: item.id) {
            let task = backgroundSession.downloadTask(withResumeData: resumeData)
            task.taskDescription = item.id
            freshTaskIdentifiers.insert(task.taskIdentifier)
            items[index].status = .downloading
            items[index].taskIdentifier = task.taskIdentifier
            persistState()
            task.resume()
            return
        }

        let staleReference = items[index].remoteReference
        items[index].status = .queued
        items[index].progress = items[index].overallProgress(ofCurrentPart: 0)
        items[index].bytesWritten = items[index].downloadedPartsBytes
        items[index].totalBytes = items[index].downloadedPartsBytes
        items[index].taskIdentifier = nil
        items[index].remoteReference = nil
        persistState()

        guard let staleReference, let services = servicesByServer[server] else {
            startNextQueuedTransfer(on: server)
            return
        }
        // Plex may hand the same queue entry back, so the stale one is removed before preparing again.
        preparationTasks[item.id] = Task { [weak self] in
            await services.downloads.cancelDownloadPreparation(staleReference)
            guard let self, !Task.isCancelled else { return }
            preparationTasks[item.id] = nil
            startNextQueuedTransfer(on: server)
        }
    }

    private func resumeDataURL(for itemID: String) -> URL {
        downloadsDirectory
            .appendingPathComponent(itemID, isDirectory: true)
            .appendingPathComponent("resume.data", isDirectory: false)
    }

    private func takeResumeData(for itemID: String) -> Data? {
        let url = resumeDataURL(for: itemID)
        defer { try? FileManager.default.removeItem(at: url) }
        guard let data = try? Data(contentsOf: url), !data.isEmpty else { return nil }
        return data
    }

    private func saveResumeData(from error: Error, itemID: String) {
        writeResumeData((error as NSError).userInfo[NSURLSessionDownloadTaskResumeData] as? Data, itemID: itemID)
    }

    private func writeResumeData(_ data: Data?, itemID: String) {
        let url = resumeDataURL(for: itemID)
        guard let data, !data.isEmpty else {
            try? FileManager.default.removeItem(at: url)
            return
        }
        do {
            try data.write(to: url, options: .atomic)
            try setExcludedFromBackup(at: url)
        } catch {
            ErrorReporter.capture(error)
        }
    }

    private func startNetworkMonitoring() {
        monitor.pathUpdateHandler = { [weak self] path in
            guard let self else { return }
            Task { @MainActor in
                self.isOnWiFi = path.usesInterfaceType(.wifi)
            }
        }
        monitor.start(queue: monitorQueue)
    }

    private func configureStorage() {
        do {
            try createDirectoryIfNeeded(at: downloadsDirectory)
            try setExcludedFromBackup(at: downloadsDirectory)
        } catch {
            lastErrorMessage = error.localizedDescription
        }
    }

    private func createDirectoryIfNeeded(at url: URL) throws {
        try FileManager.default.createDirectory(
            at: url,
            withIntermediateDirectories: true,
        )
    }

    private func setExcludedFromBackup(at url: URL) throws {
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        var mutableURL = url
        try mutableURL.setResourceValues(values)
    }

    private func downloadPosterIfAvailable(
        for mediaItem: MediaItem,
        services: MediaServices,
        destinationFolder: URL,
    ) async -> String? {
        do {
            guard let artwork = try await services.artwork.artwork(
                for: .playable(mediaItem),
                kind: .thumb,
                width: 480,
                height: 720,
            ) else { return nil }
            let data: Data = switch artwork {
            case let .data(value):
                value
            case let .url(url):
                try await URLSession.shared.data(from: url).0
            }
            guard !data.isEmpty else { return nil }
            let fileName = "poster.jpg"
            let destination = destinationFolder.appendingPathComponent(fileName, isDirectory: false)
            try data.write(to: destination, options: .atomic)
            try setExcludedFromBackup(at: destination)
            return fileName
        } catch {
            return nil
        }
    }

    private func isAlreadyScheduled(for identity: MediaIdentity, ownerID: String) -> Bool {
        items.contains { item in
            item.identity == identity && item.ownerID == ownerID && item.status != .failed
        }
    }

    private func hasActiveTranscode(on server: ServerIdentity) -> Bool {
        items.contains {
            $0.identity?.server == server
                && $0.remoteReference != nil
                && ($0.status == .preparing || $0.status == .downloading)
        }
    }

    func latestItem(for identity: MediaIdentity) -> DownloadItem? {
        items
            .filter { $0.identity == identity && isOwnedByActiveUser($0) }
            .max { $0.createdAt < $1.createdAt }
    }

    private func handleDownloadError(_ error: Error) {
        guard !Task.isCancelled, !error.isCancellation else { return }
        lastErrorMessage = error.localizedDescription
        ErrorReporter.capture(error)
    }

    private func persistState() {
        guard !isLoadingPersistedState else { return }
        do {
            if let offlineStore {
                try offlineStore.save(downloads: items)
            } else {
                // The offline database could not be opened: keep the legacy index so downloads are not lost.
                try JSONEncoder().encode(items).write(to: indexFileURL, options: .atomic)
            }
        } catch {
            ErrorReporter.capture(error)
        }
    }

    private func loadPersistedState() {
        isLoadingPersistedState = true
        defer { isLoadingPersistedState = false }
        guard let offlineStore else {
            if let data = try? Data(contentsOf: indexFileURL) {
                items = (try? JSONDecoder().decode([DownloadItem].self, from: data)) ?? []
            }
            return
        }

        migrateLegacyIndexIfNeeded(into: offlineStore)
        do {
            items = try offlineStore.allDownloads()
        } catch {
            ErrorReporter.capture(error)
            items = []
        }
    }

    /// One-time structural migration of `index.json` into the offline database. The transfer state is kept as is so
    /// `restoreRunningTasks` can resume running transfers; enrichment happens later once the server is reachable.
    private func migrateLegacyIndexIfNeeded(into store: OfflineStore) {
        guard FileManager.default.fileExists(atPath: indexFileURL.path) else { return }
        do {
            let data = try Data(contentsOf: indexFileURL)
            var legacyItems = try JSONDecoder().decode([DownloadItem].self, from: data)
            for index in legacyItems.indices {
                legacyItems[index].ownerID = nil
                legacyItems[index].enrichmentState = .pending
            }
            try store.save(downloads: legacyItems)
            let migratedURL = indexFileURL.appendingPathExtension("migrated")
            try? FileManager.default.removeItem(at: migratedURL)
            try FileManager.default.moveItem(at: indexFileURL, to: migratedURL)
        } catch {
            ErrorReporter.capture(error)
        }
    }

    private static let insufficientStorageCode = 1001
    private static let storageHeadroomBytes: Int64 = 256 * 1024 * 1024
    private static let unknownLengthReportInterval: Duration = .seconds(1)

    /// Only checkable once the server reports a length; a transcode of unknown size relies on the OS write error.
    private func hasEnoughSpace(forRemainingBytes bytes: Int64) -> Bool {
        let values = try? downloadsDirectory.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
        guard let available = values?.volumeAvailableCapacityForImportantUsage else { return true }
        return available > Self.storageHeadroomBytes && bytes < available - Self.storageHeadroomBytes
    }

    private func refreshStorageSummary() {
        let downloadsBytes = items.reduce(into: Int64(0)) { partialResult, item in
            if item.status == .completed {
                partialResult += item.metadata.fileSize ?? 0
            }
        }

        let fileSystemAttributes = try? FileManager.default.attributesOfFileSystem(forPath: NSHomeDirectory())
        let totalBytes = (fileSystemAttributes?[.systemSize] as? NSNumber)?.int64Value ?? 0
        let freeBytes = (fileSystemAttributes?[.systemFreeSize] as? NSNumber)?.int64Value ?? 0
        let usedBytes = max(0, totalBytes - freeBytes)

        storageSummary = DownloadStorageSummary(
            totalBytes: totalBytes,
            usedBytes: usedBytes,
            availableBytes: freeBytes,
            downloadsBytes: downloadsBytes,
        )
    }

    private func persistMetadataFile(for item: DownloadItem) {
        let folderURL = downloadsDirectory.appendingPathComponent(item.id, isDirectory: true)
        let metadataURL = folderURL.appendingPathComponent("metadata.json", isDirectory: false)

        do {
            let data = try JSONEncoder().encode(item.metadata)
            try data.write(to: metadataURL, options: .atomic)
            try setExcludedFromBackup(at: metadataURL)
        } catch {}
    }

    private func updateItem(_ transform: (inout DownloadItem) -> Void, matchingTask task: URLSessionTask) {
        guard let index = itemIndex(for: task) else { return }
        transform(&items[index])
    }

    private func itemIndex(for task: URLSessionTask) -> Int? {
        if let description = task.taskDescription {
            guard let index = items.firstIndex(where: { $0.id == description }),
                  items[index].taskIdentifier == task.taskIdentifier
            else { return nil }
            return index
        }

        return items.firstIndex(where: { $0.taskIdentifier == task.taskIdentifier })
    }

    /// A transfer can finish right as its download is paused; the file is kept rather than downloaded again.
    private func pausedItemIndex(finishedBy task: URLSessionTask) -> Int? {
        guard let description = task.taskDescription else { return nil }
        return items.firstIndex {
            $0.id == description && $0.taskIdentifier == nil
                && ($0.status == .paused || ($0.status == .queued && pauseTeardowns[$0.id] != nil))
        }
    }

    private func restoreRunningTasks() async {
        let tasks = await allTasks()
        let runningTaskIDs = Set(tasks.map(\.taskIdentifier))
        await stopOrphanedTasks(tasks)

        for index in items.indices {
            if let taskIdentifier = items[index].taskIdentifier, runningTaskIDs.contains(taskIdentifier) {
                items[index].status = .downloading
                items[index].errorMessage = nil
            } else if items[index].status == .preparing {
                continue
            } else if items[index].status.isActive {
                // The task identifier is kept so the cancellation iOS delivers after a force quit, which
                // carries the resume data, still finds this download.
                items[index].status = .failed
                items[index].errorMessage = String(localized: "downloads.status.interrupted")
            }
        }

        persistState()
    }

    /// A transfer whose download was paused or deleted right before the app was killed keeps running in the
    /// background session; a paused direct download keeps what it already received.
    private func stopOrphanedTasks(_ tasks: [URLSessionTask]) async {
        let knownTaskIDs = Set(items.compactMap(\.taskIdentifier))
        for task in tasks where !knownTaskIDs.contains(task.taskIdentifier) {
            let pausedItem = items.first {
                $0.id == task.taskDescription && $0.status == .paused && $0.remoteReference == nil
            }
            if let pausedItem, let downloadTask = task as? URLSessionDownloadTask {
                let resumeData = await downloadTask.cancelByProducingResumeData()
                writeResumeData(resumeData, itemID: pausedItem.id)
            } else {
                task.cancel()
            }
        }
    }

    private func allTasks() async -> [URLSessionTask] {
        await withCheckedContinuation { continuation in
            backgroundSession.getAllTasks { tasks in
                continuation.resume(returning: tasks)
            }
        }
    }

    private func cancelTask(with identifier: Int) async {
        let tasks = await allTasks()
        tasks.first { $0.taskIdentifier == identifier }?.cancel()
    }

    private func startTransfer(itemID: String, request sourceRequest: URLRequest) {
        guard let index = items.firstIndex(where: { $0.id == itemID }) else { return }
        var request = sourceRequest
        let allowsCellularAccess = items[index].allowsCellularAccess
            ?? !settingsManager.downloads.wifiOnly
        request.allowsCellularAccess = allowsCellularAccess
        request.allowsConstrainedNetworkAccess = allowsCellularAccess
        request.allowsExpensiveNetworkAccess = allowsCellularAccess
        let task = backgroundSession.downloadTask(with: request)
        task.taskDescription = itemID
        freshTaskIdentifiers.insert(task.taskIdentifier)
        items[index].allowsCellularAccess = allowsCellularAccess
        items[index].status = .downloading
        items[index].progress = 0
        items[index].taskIdentifier = task.taskIdentifier
        items[index].errorMessage = nil
        persistState()
        task.resume()
    }

    private func startPreparationPolling(for itemID: String, services: MediaServices) {
        guard preparationTasks[itemID] == nil else { return }
        preparationTasks[itemID] = Task { [weak self] in
            guard let self else { return }
            defer { preparationTasks[itemID] = nil }
            while !Task.isCancelled {
                guard let index = items.firstIndex(where: { $0.id == itemID }),
                      items[index].status == .preparing,
                      let reference = items[index].remoteReference
                else { return }
                do {
                    switch try await services.downloads.refreshDownloadPreparation(reference) {
                    case let .preparing(progress):
                        if let progress {
                            items[index].progress = items[index].overallProgress(ofCurrentPart: progress)
                        }
                        persistState()
                    case let .ready(request):
                        startTransfer(itemID: itemID, request: request)
                        return
                    case let .failed(message):
                        items[index].status = .failed
                        items[index].errorMessage = message
                        items[index].remoteReference = nil
                        let server = items[index].identity?.server
                        persistState()
                        await services.downloads.cancelDownloadPreparation(reference)
                        if let server {
                            startNextQueuedTransfer(on: server)
                        }
                        return
                    }
                } catch {
                    guard !Task.isCancelled, !error.isCancellation else { return }
                    ErrorReporter.capture(error)
                }
                try? await Task.sleep(for: .seconds(2))
            }
        }
    }

    private func startNextQueuedTransfer(on server: ServerIdentity) {
        guard !hasActiveTranscode(on: server),
              let services = servicesByServer[server],
              let item = items
                  .filter({ $0.identity?.server == server && $0.status == .queued && pauseTeardowns[$0.id] == nil })
                  .min(by: { $0.createdAt < $1.createdAt }),
              preparationTasks[item.id] == nil
        else { return }

        if let request = pendingRequestsByItemID.removeValue(forKey: item.id) {
            startTransfer(itemID: item.id, request: request)
            return
        }
        if case .plex? = item.remoteReference {
            guard let index = items.firstIndex(where: { $0.id == item.id }) else { return }
            items[index].status = .preparing
            persistState()
            startPreparationPolling(for: item.id, services: services)
            return
        }

        preparationTasks[item.id] = Task { [weak self] in
            guard let self else { return }
            let needsPolling = await prepareQueuedDownload(item, services: services)
            // A cancelled preparation no longer owns this slot: a resume may already have taken it.
            guard !Task.isCancelled else { return }
            // Released before polling starts, since the polling task takes over this slot.
            preparationTasks[item.id] = nil
            if needsPolling {
                startPreparationPolling(for: item.id, services: services)
            }
        }
    }

    /// Returns whether the server is still preparing the file and must be polled.
    private func prepareQueuedDownload(_ item: DownloadItem, services: MediaServices) async -> Bool {
        do {
            let preparation = try await services.downloads.prepareDownload(
                itemID: item.itemID,
                quality: item.metadata.requestedQuality,
                tracks: item.trackPreference ?? .serverDefault,
                version: item.metadata.versionID.map { .explicit(versionID: $0) } ?? .automatic,
                partIndex: item.metadata.pendingPartIndex ?? 0,
            )
            guard !Task.isCancelled,
                  let index = items.firstIndex(where: { $0.id == item.id }),
                  items[index].status == .queued
            else {
                // Paused or deleted while the server was preparing: nothing will clean this entry up later.
                if let reference = preparation.remoteReference {
                    await services.downloads.cancelDownloadPreparation(reference)
                }
                return false
            }
            items[index].remoteReference = preparation.remoteReference
            items[index].metadata.effectiveQuality = preparation.effectiveQuality
            items[index].metadata.audioTitle = preparation.audioTitle
            items[index].metadata.subtitleTitle = preparation.subtitleTitle
            items[index].metadata.versionID = preparation.versionID
            items[index].metadata.versionLabel = preparation.versionLabel
            sidecarsByItemID[item.id] = preparation.sidecars
            persistState()
            if let request = preparation.request {
                startTransfer(itemID: item.id, request: request)
                return false
            }
            items[index].status = .preparing
            persistState()
            return true
        } catch {
            guard !Task.isCancelled, !error.isCancellation,
                  let index = items.firstIndex(where: { $0.id == item.id })
            else { return false }
            items[index].status = .failed
            items[index].errorMessage = error.localizedDescription
            persistState()
            ErrorReporter.capture(error)
            if let server = item.identity?.server {
                startNextQueuedTransfer(on: server)
            }
            return false
        }
    }

    private func sanitizeFileName(_ value: String) -> String {
        value.replacingOccurrences(
            of: "[^a-zA-Z0-9._-]",
            with: "_",
            options: .regularExpression,
        )
    }

    private func resolveDownloadDestination(
        for item: DownloadItem,
        response: URLResponse?,
        partIndex: Int?,
    ) -> URL {
        let folderURL = downloadsDirectory.appendingPathComponent(item.id, isDirectory: true)
        let suggestedName = (response?.suggestedFilename).flatMap { sanitizeFileName($0) }
        let fallback = sanitizeFileName(item.metadata.title) + ".mp4"
        let fileName = suggestedName?.isEmpty == false ? suggestedName! : fallback
        // Every part of a split version can carry the same server file name.
        let partPrefix = partIndex.map { "part\($0 + 1)-" } ?? ""
        return folderURL.appendingPathComponent(partPrefix + fileName, isDirectory: false)
    }

    private func completeDownload(task: URLSessionDownloadTask, stagedLocation: URL) async {
        freshTaskIdentifiers.remove(task.taskIdentifier)
        unknownLengthReportTimes.removeValue(forKey: task.taskIdentifier)
        stopMeasuringSpeed(ofTask: task.taskIdentifier)
        guard let index = itemIndex(for: task) ?? pausedItemIndex(finishedBy: task) else {
            try? FileManager.default.removeItem(at: stagedLocation)
            return
        }
        // URLSession hands over the body of an error response as a finished file.
        let stagedSize = (try? FileManager.default.attributesOfItem(atPath: stagedLocation.path)[.size] as? NSNumber)?
            .int64Value ?? 0
        if let message = DownloadedFileValidation.failureMessage(response: task.response, fileSize: stagedSize) {
            try? FileManager.default.removeItem(at: stagedLocation)
            failDownload(task: task, error: NSError(
                domain: "Strimr.DownloadManager",
                code: (task.response as? HTTPURLResponse)?.statusCode ?? 0,
                userInfo: [NSLocalizedDescriptionKey: message],
            ))
            return
        }

        let item = items[index]
        let partIndex = item.metadata.pendingPartIndex
        let destination = resolveDownloadDestination(for: item, response: task.response, partIndex: partIndex)

        do {
            try createDirectoryIfNeeded(at: destination.deletingLastPathComponent())

            if FileManager.default.fileExists(atPath: destination.path) {
                try FileManager.default.removeItem(at: destination)
            }

            try FileManager.default.moveItem(at: stagedLocation, to: destination)
            try setExcludedFromBackup(at: destination)

            let fileAttributes = try FileManager.default.attributesOfItem(atPath: destination.path)
            let fileSize = (fileAttributes[.size] as? NSNumber)?.int64Value ?? 0

            items[index].taskIdentifier = nil
            items[index].errorMessage = nil
            if let partIndex {
                items[index].metadata.videoParts[partIndex].fileName = destination.lastPathComponent
                items[index].metadata.videoParts[partIndex].fileSize = fileSize
                if partIndex == 0 {
                    items[index].metadata.videoFileName = destination.lastPathComponent
                }
            } else {
                items[index].metadata.videoFileName = destination.lastPathComponent
                items[index].metadata.fileSize = fileSize
            }
            let hasPendingPart = items[index].metadata.pendingPartIndex != nil
            if hasPendingPart {
                items[index].progress = items[index].overallProgress(ofCurrentPart: 0)
            } else {
                items[index].status = .completed
                items[index].progress = 1
                items[index].bytesWritten = items[index].metadata.isMultipart
                    ? items[index].downloadedPartsBytes
                    : fileSize
                items[index].totalBytes = items[index].bytesWritten
            }
            try? FileManager.default.removeItem(at: resumeDataURL(for: item.id))

            await persistSidecars(
                forItemID: item.id,
                folderURL: destination.deletingLastPathComponent(),
                partIndex: partIndex,
            )

            // The download can be deleted while its sidecars or the server cleanup are awaited.
            guard var index = items.firstIndex(where: { $0.id == item.id }) else { return }
            if let reference = items[index].remoteReference,
               let server = items[index].identity?.server,
               let services = servicesByServer[server]
            {
                await services.downloads.cancelDownloadPreparation(reference)
                guard let refreshedIndex = items.firstIndex(where: { $0.id == item.id }) else { return }
                index = refreshedIndex
                items[index].remoteReference = nil
            }

            if items[index].metadata.isMultipart, !hasPendingPart {
                items[index].metadata.fileSize = items[index].downloadedPartsBytes
            }
            // The next part goes through the queue like a new download, so it is prepared (or transcoded) in turn.
            if hasPendingPart, items[index].status == .downloading {
                items[index].status = .queued
            }
            persistMetadataFile(for: items[index])
            persistState()
            refreshStorageSummary()
            if let server = items[index].identity?.server {
                startNextQueuedTransfer(on: server)
            }
        } catch {
            items[index].status = .failed
            items[index].taskIdentifier = nil
            items[index].errorMessage = error.localizedDescription
            persistState()
            if let server = items[index].identity?.server {
                startNextQueuedTransfer(on: server)
            }
        }
    }

    private func persistSidecars(forItemID itemID: String, folderURL: URL, partIndex: Int?) async {
        defer { sidecarsByItemID[itemID] = nil }
        guard let item = items.first(where: { $0.id == itemID }) else { return }
        if sidecarsByItemID[itemID] == nil,
           let server = item.identity?.server,
           let services = servicesByServer[server]
        {
            do {
                sidecarsByItemID[itemID] = try await services.downloads.downloadSidecars(
                    itemID: item.itemID,
                    tracks: item.trackPreference ?? .serverDefault,
                    versionID: item.metadata.versionID,
                    isTranscoded: item.remoteReference != nil,
                    partIndex: partIndex ?? 0,
                )
            } catch {
                guard !Task.isCancelled, !error.isCancellation else { return }
                ErrorReporter.capture(error)
            }
        }
        let allowsCellularAccess = item.allowsCellularAccess ?? !settingsManager.downloads.wifiOnly
        var files: [DownloadedSubtitleFile] = []
        var totalSize: Int64 = 0
        for (offset, sidecar) in (sidecarsByItemID[itemID] ?? []).enumerated() {
            do {
                var request = sidecar.request
                request.allowsCellularAccess = allowsCellularAccess
                request.allowsConstrainedNetworkAccess = allowsCellularAccess
                request.allowsExpensiveNetworkAccess = allowsCellularAccess
                let (data, response) = try await URLSession.shared.data(for: request)
                // A download deleted meanwhile has lost its folder.
                guard items.contains(where: { $0.id == itemID }) else { return }
                guard let httpResponse = response as? HTTPURLResponse,
                      200 ..< 300 ~= httpResponse.statusCode,
                      !data.isEmpty
                else { continue }
                let partPrefix = partIndex.map { "p\($0 + 1)-" } ?? ""
                let fileName = "subtitle-\(partPrefix)\(offset).\(sanitizeFileName(sidecar.fileExtension))"
                let url = folderURL.appendingPathComponent(fileName, isDirectory: false)
                try data.write(to: url, options: .atomic)
                try setExcludedFromBackup(at: url)
                files.append(DownloadedSubtitleFile(
                    fileName: fileName,
                    title: sidecar.title,
                    language: sidecar.language,
                    codec: sidecar.codec,
                    isForced: sidecar.isForced,
                    isHearingImpaired: sidecar.isHearingImpaired,
                ))
                totalSize += Int64(data.count)
            } catch {
                guard !Task.isCancelled, !error.isCancellation else { return }
                ErrorReporter.capture(error)
            }
        }
        guard let index = items.firstIndex(where: { $0.id == itemID }) else { return }
        if let partIndex, items[index].metadata.videoParts.indices.contains(partIndex) {
            items[index].metadata.videoParts[partIndex].subtitleFiles = files
            items[index].metadata.videoParts[partIndex].fileSize =
                (items[index].metadata.videoParts[partIndex].fileSize ?? 0) + totalSize
        } else {
            items[index].metadata.subtitleFiles = files
            items[index].metadata.fileSize = (items[index].metadata.fileSize ?? 0) + totalSize
        }
    }

    private nonisolated static func stageDownloadFile(at location: URL) throws -> URL {
        let stagingDirectory = FileManager.default.temporaryDirectory
            .appendingPathComponent("strimr-download-staging", isDirectory: true)
        try FileManager.default.createDirectory(
            at: stagingDirectory,
            withIntermediateDirectories: true,
        )

        let stagedURL = stagingDirectory.appendingPathComponent(UUID().uuidString, isDirectory: false)
        if FileManager.default.fileExists(atPath: stagedURL.path) {
            try FileManager.default.removeItem(at: stagedURL)
        }
        try FileManager.default.moveItem(at: location, to: stagedURL)
        return stagedURL
    }

    private func failDownload(task: URLSessionTask, error: Error) {
        freshTaskIdentifiers.remove(task.taskIdentifier)
        unknownLengthReportTimes.removeValue(forKey: task.taskIdentifier)
        stopMeasuringSpeed(ofTask: task.taskIdentifier)
        guard let index = itemIndex(for: task) else { return }
        let itemID = items[index].id
        guard !ignoredCompletionIDs.contains(itemID) else {
            ignoredCompletionIDs.remove(itemID)
            return
        }

        let reference = items[index].remoteReference
        // A transcode is torn down on the server below, so only a direct download can resume.
        if reference == nil {
            saveResumeData(from: error, itemID: itemID)
        }
        items[index].status = .failed
        items[index].taskIdentifier = nil
        items[index].remoteReference = nil
        // A force quit surfaces as a cancellation once the app is relaunched.
        items[index].errorMessage = error.isCancellation
            ? String(localized: "downloads.status.interrupted")
            : error.localizedDescription
        let server = items[index].identity?.server
        persistState()
        if let reference, let server, let services = servicesByServer[server] {
            Task { await services.downloads.cancelDownloadPreparation(reference) }
        }
        if let server {
            startNextQueuedTransfer(on: server)
        }
    }

    nonisolated func urlSession(
        _: URLSession,
        downloadTask: URLSessionDownloadTask,
        didWriteData _: Int64,
        totalBytesWritten: Int64,
        totalBytesExpectedToWrite: Int64,
    ) {
        let receivedAt = ContinuousClock.now
        Task { @MainActor in
            guard let index = itemIndex(for: downloadTask) else { return }
            measureSpeed(ofTask: downloadTask.taskIdentifier, totalBytes: totalBytesWritten, at: receivedAt)
            // Live transcodes send no length: publish the first bytes, then update at most once per second.
            guard totalBytesExpectedToWrite > 0 else {
                guard totalBytesWritten > 0 else { return }
                let now = ContinuousClock().now
                if let lastReport = unknownLengthReportTimes[downloadTask.taskIdentifier],
                   lastReport.duration(to: now) < Self.unknownLengthReportInterval
                {
                    return
                }
                unknownLengthReportTimes[downloadTask.taskIdentifier] = now
                items[index].status = .downloading
                items[index].progress = items[index].overallProgress(ofCurrentPart: 0)
                items[index].totalBytes = 0
                items[index].bytesWritten = items[index].downloadedPartsBytes + totalBytesWritten
                persistState()
                return
            }
            let previousProgress = progressByTaskIdentifier[downloadTask.taskIdentifier] ?? -1
            let receivedBytes = max(totalBytesWritten, downloadTask.countOfBytesReceived)
            let remainingBytes = max(0, totalBytesExpectedToWrite - receivedBytes)
            // Only tasks created by this manager instance receive a capacity preflight.
            if freshTaskIdentifiers.remove(downloadTask.taskIdentifier) != nil,
               remainingBytes > 0, !hasEnoughSpace(forRemainingBytes: remainingBytes)
            {
                failDownload(task: downloadTask, error: NSError(
                    domain: "Strimr.DownloadManager",
                    code: Self.insufficientStorageCode,
                    userInfo: [NSLocalizedDescriptionKey: String(localized: "downloads.status.insufficientStorage")],
                ))
                downloadTask.cancel()
                return
            }
            let progress = Double(totalBytesWritten) / Double(totalBytesExpectedToWrite)
            guard progress - previousProgress >= 0.01 || progress == 1 else { return }
            progressByTaskIdentifier[downloadTask.taskIdentifier] = progress

            updateItem({ item in
                item.status = .downloading
                item.progress = item.overallProgress(ofCurrentPart: progress)
                item.bytesWritten = item.downloadedPartsBytes + totalBytesWritten
                item.totalBytes = item.downloadedPartsBytes + totalBytesExpectedToWrite
            }, matchingTask: downloadTask)
            persistState()
        }
    }

    nonisolated func urlSession(
        _: URLSession,
        downloadTask: URLSessionDownloadTask,
        didFinishDownloadingTo location: URL,
    ) {
        do {
            let stagedURL = try Self.stageDownloadFile(at: location)
            Task { @MainActor in
                await completeDownload(task: downloadTask, stagedLocation: stagedURL)
            }
        } catch {
            Task { @MainActor in
                failDownload(task: downloadTask, error: error)
            }
        }
    }

    nonisolated func urlSession(
        _: URLSession,
        task: URLSessionTask,
        didCompleteWithError error: Error?,
    ) {
        guard let error else { return }
        Task { @MainActor in
            failDownload(task: task, error: error)
        }
    }

    nonisolated func urlSessionDidFinishEvents(forBackgroundURLSession _: URLSession) {
        Task { @MainActor in
            backgroundEventsCompletionHandler?()
            backgroundEventsCompletionHandler = nil
        }
    }
}
