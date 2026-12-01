import Foundation
import Observation

@MainActor
@Observable
final class LibraryCollectionsViewModel {
    let library: Library
    var items: [MediaDisplayItem] = []
    var isLoading = false
    var isLoadingMore = false
    var errorMessage: String?
    var mosaicItemsByCollectionID: [String: [MediaDisplayItem]] = [:]
    private var reachedEnd = false
    private var loadingMosaicIDs: Set<String> = []
    private(set) var mosaicGeneration = 0

    @ObservationIgnored private let service: any MediaLibraryService
    @ObservationIgnored private let detailService: any MediaDetailService
    @ObservationIgnored private var refreshGate = AutomaticRefreshGate()

    init(library: Library, services: MediaServices) {
        self.library = library
        service = services.library
        detailService = services.detail
    }

    func load() async {
        guard refreshGate.startInitialLoadIfNeeded() else { return }
        await reload()
    }

    func reload() async {
        await fetch(reset: true, preservingExistingContent: false)
    }

    func refreshIfNeeded(now: Date = Date()) async {
        guard refreshGate.shouldRefresh(now: now, isLoading: isLoading || isLoadingMore) else { return }
        await fetch(reset: true, preservingExistingContent: true)
    }

    func loadMore() async {
        guard !isLoading, !isLoadingMore, !reachedEnd else { return }
        await fetch(reset: false, preservingExistingContent: false)
    }

    private func fetch(reset: Bool, preservingExistingContent: Bool) async {
        if reset {
            isLoading = true
        } else {
            isLoadingMore = true
        }
        errorMessage = nil
        defer {
            isLoading = false
            isLoadingMore = false
        }

        do {
            let allItems = try await service.collections(in: library).map(MediaDisplayItem.collection)
            let start = reset ? 0 : items.count
            let newItems = Array(allItems.dropFirst(start).prefix(20))
            let total = allItems.count

            if reset {
                invalidateMosaics()
                items = newItems
            } else {
                items.append(contentsOf: newItems)
            }
            reachedEnd = items.count >= total || newItems.isEmpty
        } catch {
            handleLoadError(
                error.localizedDescription,
                reset: reset,
                preservingExistingContent: preservingExistingContent,
            )
        }
    }

    func loadMosaic(for item: MediaDisplayItem) async {
        guard case let .collection(collection) = item,
              collection.thumbPath == nil || collection.artPath == nil,
              collection.childCount != 0,
              mosaicItemsByCollectionID[collection.id] == nil,
              loadingMosaicIDs.insert(collection.id).inserted
        else { return }
        let generation = mosaicGeneration
        defer {
            if generation == mosaicGeneration {
                loadingMosaicIDs.remove(collection.id)
            }
        }

        if let children = try? await detailService.collectionItems(id: collection.id), !children.isEmpty {
            guard generation == mosaicGeneration else { return }
            mosaicItemsByCollectionID[collection.id] = Array(children.prefix(4))
        }
    }

    private func invalidateMosaics() {
        mosaicGeneration &+= 1
        mosaicItemsByCollectionID = [:]
        loadingMosaicIDs = []
    }

    private func resetState(error: String? = nil) {
        items = []
        errorMessage = error
        isLoading = false
        isLoadingMore = false
        reachedEnd = false
        invalidateMosaics()
    }

    private func handleLoadError(_ message: String, reset: Bool, preservingExistingContent: Bool) {
        if preservingExistingContent, !items.isEmpty {
            errorMessage = nil
            isLoading = false
            isLoadingMore = false
        } else if reset {
            resetState(error: message)
        } else {
            errorMessage = message
            isLoadingMore = false
        }
    }
}
