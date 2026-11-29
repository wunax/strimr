@testable import Strimr
import Testing

struct ParentalRulesTests {
    private let server = ServerIdentity(provider: .plex, id: "server")
    private let resolver = ContentRatingAgeResolver()

    private func subject(
        libraryID: String? = "1",
        rating: String? = nil,
        ratingAge: Int? = nil,
        root: ParentalSubject.Root = .itself,
    ) -> ParentalSubject {
        ParentalSubject(server: server, libraryID: libraryID, rating: rating, ratingAge: ratingAge, root: root)
    }

    private func verdict(_ subject: ParentalSubject, _ controls: ParentalControls) -> ParentalVerdict {
        ParentalRules.verdict(for: subject, controls: controls, resolver: resolver)
    }

    @Test func `the age limit lets through ratings up to it`() {
        let controls = ParentalControls(maxAge: 10)
        #expect(verdict(subject(rating: "PG"), controls) == .allowed)
        #expect(verdict(subject(rating: "PG-13"), controls) == .blocked(.rating))
    }

    @Test func `unrated items follow the unrated setting`() {
        #expect(verdict(subject(), ParentalControls(maxAge: 10)) == .blocked(.unrated))
        #expect(verdict(subject(), ParentalControls(maxAge: 10, allowsUnrated: true)) == .allowed)
        #expect(verdict(subject(rating: "Not Rated"), ParentalControls(maxAge: 10)) == .blocked(.unrated))
    }

    @Test func `an item over the limit stays blocked when its series cannot be loaded`() {
        let controls = ParentalControls(maxAge: 10, allowsUnrated: true)
        #expect(verdict(subject(rating: "TV-MA", root: .unavailable), controls) == .blocked(.rating))
        #expect(verdict(subject(rating: "TV-G", root: .unavailable), controls) == .allowed)
        #expect(verdict(subject(rating: "TV-G", root: .unavailable), ParentalControls(maxAge: 10)) ==
            .blocked(.unrated))
    }

    @Test func `without an age limit, ratings do not matter`() {
        let controls = ParentalControls(
            libraries: .only([LibraryIdentity(server: server, libraryID: "1")]),
            maxAge: nil,
        )
        #expect(verdict(subject(rating: "R"), controls) == .allowed)
        #expect(verdict(subject(), controls) == .allowed)
    }

    @Test func `only the allowed libraries pass`() {
        let controls = ParentalControls(
            libraries: .only([LibraryIdentity(server: server, libraryID: "1")]),
            maxAge: nil,
        )
        #expect(verdict(subject(libraryID: "1"), controls) == .allowed)
        #expect(verdict(subject(libraryID: "2"), controls) == .blocked(.library))
        #expect(verdict(subject(libraryID: nil), controls) == .blocked(.library))
    }

    @Test func `a library of another server is not allowed`() {
        let other = ServerIdentity(provider: .plex, id: "other")
        let controls = ParentalControls(libraries: .only([LibraryIdentity(server: other, libraryID: "1")]), maxAge: nil)
        #expect(verdict(subject(libraryID: "1"), controls) == .blocked(.library))
    }

    @Test func `the library of the series record counts for its episodes`() {
        let controls = ParentalControls(
            libraries: .only([LibraryIdentity(server: server, libraryID: "4")]),
            maxAge: nil,
        )
        let record = ParentalRecord(libraryID: "4", rating: "TV-Y", ratingAge: nil)
        #expect(verdict(subject(libraryID: nil, root: .resolved(record)), controls) == .allowed)
    }

    @Test func `an episode without rating takes the series rating`() {
        let controls = ParentalControls(maxAge: 7)
        let kids = ParentalRecord(libraryID: nil, rating: "TV-Y7", ratingAge: nil)
        let teens = ParentalRecord(libraryID: nil, rating: "TV-14", ratingAge: nil)
        #expect(verdict(subject(root: .resolved(kids)), controls) == .allowed)
        #expect(verdict(subject(root: .resolved(teens)), controls) == .blocked(.rating))
    }

    @Test func `the stricter of the episode and its series wins`() {
        let controls = ParentalControls(maxAge: 10)
        let series = ParentalRecord(libraryID: nil, rating: "TV-PG", ratingAge: nil)
        #expect(verdict(subject(rating: "TV-14", root: .resolved(series)), controls) == .blocked(.rating))
        #expect(verdict(subject(rating: "TV-G", root: .resolved(series)), controls) == .allowed)
    }

    @Test func `an episode whose series could not be loaded is unrated`() {
        let controls = ParentalControls(maxAge: 16)
        #expect(verdict(subject(rating: "TV-G", root: .unavailable), controls) == .blocked(.unrated))
    }

    @Test func `Plex's own age is used when the rating is unknown`() {
        let controls = ParentalControls(maxAge: 10)
        let record = ParentalRecord(libraryID: nil, rating: "Banned", ratingAge: 8)
        #expect(verdict(subject(rating: "Banned", root: .resolved(record)), controls) == .allowed)
        let missing = ParentalRecord(libraryID: nil, rating: nil, ratingAge: 12)
        #expect(verdict(subject(root: .resolved(missing)), controls) == .blocked(.rating))
    }
}
