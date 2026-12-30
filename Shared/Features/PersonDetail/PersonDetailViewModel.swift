import Foundation
import Observation

@MainActor
@Observable
final class PersonDetailViewModel {
    var person: Person
    var items: [MediaDisplayItem] = []
    var isLoadingPerson = false
    var isLoadingMedia = false
    var personErrorMessage: String?
    var mediaErrorMessage: String?
    var imageResource: ArtworkResource?
    private(set) var details: PersonDetails?

    @ObservationIgnored private let services: MediaServices
    @ObservationIgnored private var hasLoaded = false
    @ObservationIgnored private var loadGeneration = 0

    init(person: Person, services: MediaServices) {
        self.person = person
        self.services = services
    }

    var isLoading: Bool {
        isLoadingPerson || isLoadingMedia
    }

    /// Runs until it completes once. Leaving the page cancels a load, and coming back starts the next one, even while
    /// the cancelled one still unwinds: only the newest load publishes.
    func load() async {
        guard !hasLoaded else { return }
        loadGeneration += 1
        let generation = loadGeneration
        isLoadingMedia = false

        await loadPerson(generation)
        guard isCurrent(generation) else { return }

        // The titles never wait for the biography, which can come from a slower service.
        async let details: Void = loadDetails(generation)
        await loadMedia(generation)
        await details

        if isCurrent(generation) {
            hasLoaded = true
        }
    }

    private func isCurrent(_ generation: Int) -> Bool {
        generation == loadGeneration && !Task.isCancelled
    }

    private func loadPerson(_ generation: Int) async {
        isLoadingPerson = true
        personErrorMessage = nil
        defer {
            if generation == loadGeneration {
                isLoadingPerson = false
            }
        }

        do {
            let loadedPerson = try await services.detail.person(id: person.id)
            guard isCurrent(generation) else { return }
            person = loadedPerson

            let artwork = try await services.artwork.artwork(path: loadedPerson.thumbPath, width: 480, height: 480)
            guard isCurrent(generation) else { return }
            imageResource = artwork
        } catch {
            guard isCurrent(generation), !error.isCancellation else { return }
            ErrorReporter.capture(error)
            personErrorMessage = String(localized: "person.detail.error.loadFailed")
        }
    }

    /// The page is complete without the details, so a failure stays silent.
    private func loadDetails(_ generation: Int) async {
        do {
            let loadedDetails = try await services.detail.personDetails(for: person)
            guard isCurrent(generation) else { return }
            details = loadedDetails
        } catch {}
    }

    private func loadMedia(_ generation: Int) async {
        isLoadingMedia = true
        mediaErrorMessage = nil
        defer {
            if generation == loadGeneration {
                isLoadingMedia = false
            }
        }

        do {
            let loadedItems = try await services.detail.personMedia(id: person.id)
            guard isCurrent(generation) else { return }
            items = loadedItems
        } catch {
            guard isCurrent(generation), !error.isCancellation else { return }
            ErrorReporter.capture(error)
            mediaErrorMessage = String(localized: "person.detail.error.loadFailed")
        }
    }
}
