@testable import Strimr
import Testing

struct ContentRatingAgeResolverTests {
    private let resolver = ContentRatingAgeResolver()

    @Test func `US movie and TV ratings map to their age`() {
        #expect(resolver.resolve("G") == .age(0))
        #expect(resolver.resolve("PG") == .age(10))
        #expect(resolver.resolve("PG-13") == .age(13))
        #expect(resolver.resolve("R") == .age(17))
        #expect(resolver.resolve("TV-Y7") == .age(7))
        #expect(resolver.resolve("TV-14") == .age(14))
        #expect(resolver.resolve("TV-MA") == .age(17))
    }

    @Test func `TV content descriptors keep the base rating`() {
        #expect(resolver.resolve("TV-PG-LV") == .age(10))
        #expect(resolver.resolve("TV-14-D") == .age(14))
    }

    @Test func `country prefixes, case and spaces are ignored`() {
        #expect(resolver.resolve("fr/-12") == .age(12))
        #expect(resolver.resolve("gb/15") == .age(15))
        #expect(resolver.resolve("de/FSK 16") == .age(16))
        #expect(resolver.resolve("pg-13") == .age(13))
    }

    @Test func `numeric and European ratings are read`() {
        #expect(resolver.resolve("-10") == .age(10))
        #expect(resolver.resolve("16+") == .age(16))
        #expect(resolver.resolve("12A") == .age(12))
        #expect(resolver.resolve("TP") == .age(0))
        #expect(resolver.resolve("FSK0") == .age(0))
    }

    @Test func `missing and not rated values are unrated`() {
        #expect(resolver.resolve(nil) == .unrated)
        #expect(resolver.resolve("") == .unrated)
        #expect(resolver.resolve("Not Rated") == .unrated)
        #expect(resolver.resolve("NR") == .unrated)
        #expect(resolver.resolve("Unrated") == .unrated)
    }

    @Test func `unknown ratings are told apart from unrated ones`() {
        #expect(resolver.resolve("Banned") == .unknown)
        #expect(resolver.resolve("XYZ12") == .unknown)
    }

    @Test func `the server table wins over the built-in one`() {
        let server = ContentRatingAgeResolver(serverRatings: ["PG": 8, "Custom Kids": 3])
        #expect(server.resolve("PG") == .age(8))
        #expect(server.resolve("custom kids") == .age(3))
        #expect(server.resolve("PG-13") == .age(13))
    }

    @Test func `a server table on Jellyfin's old 1 to 10 scale is ignored`() {
        let server = ContentRatingAgeResolver(serverRatings: ["G": 1, "PG": 5, "PG-13": 7, "R": 9, "TV-MA": 9])
        #expect(server.resolve("R") == .age(17))
        #expect(server.resolve("PG") == .age(10))
        #expect(server.serverRatings["R"] == 9)
    }
}
