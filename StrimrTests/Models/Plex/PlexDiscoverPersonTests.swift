import Foundation
@testable import Strimr
import Testing

struct PlexDiscoverPersonTests {
    private func details(_ person: String) throws -> PersonDetails? {
        let json = #"{"MediaContainer": {"size": 1, "Metadata": [\#(person)]}}"#
        return try JSONDecoder().decode(PlexDiscoverPersonResponse.self, from: Data(json.utf8)).person
            .flatMap(PersonDetails.init(discoverPerson:))
    }

    @Test func `maps every field`() throws {
        let details = try #require(try details("""
        {
          "title": "Jane Doe",
          "summary": "Jane Doe was an actor.",
          "bornAt": "1955-11-30",
          "diedAt": "2022-11-10",
          "birthPlace": " Example Town",
          "knownFor": "Acting",
          "CreditType": [{ "type": "producer", "title": "Producer", "count": 3 }],
          "External": [
            { "source": "instagram", "url": "https://www.instagram.com/janedoe" },
            { "id": "twitter", "value": "@janedoe" }
          ]
        }
        """))

        #expect(details.role == .actor)
        #expect(details.biography == "Jane Doe was an actor.")
        #expect(details.birthDate == CalendarDay(year: 1955, month: 11, day: 30))
        #expect(details.deathDate == CalendarDay(year: 2022, month: 11, day: 10))
        #expect(details.birthPlace == "Example Town")
        #expect(details.socialLinks.map(\.network) == [.instagram, .twitter])
        #expect(details.socialLinks.map(\.url.absoluteString) == [
            "https://www.instagram.com/janedoe", "https://x.com/janedoe",
        ])
    }

    @Test func `a malformed field does not cost the others`() throws {
        let details = try #require(try details("""
        {
          "summary": "Jane Doe is a director.",
          "bornAt": 1955,
          "diedAt": "unknown",
          "birthPlace": ["Example Town"],
          "knownFor": null,
          "CreditType": ["odd", { "type": "appeared" }, { "type": "director" }],
          "External": ["odd", { "id": 5 }, { "id": "imdb", "value": "nm0000001" }]
        }
        """))

        #expect(details == PersonDetails(role: .director, biography: "Jane Doe is a director."))
    }

    @Test func `an unknown person has no details`() throws {
        let empty = Data(#"{"MediaContainer": {"size": 0, "totalSize": 0}}"#.utf8)

        #expect(try JSONDecoder().decode(PlexDiscoverPersonResponse.self, from: empty).person == nil)
        #expect(try details("{}") == nil)
    }

    @Test(arguments: ["{}", "[42]"])
    func `an unreadable answer is no unknown person`(metadata: String) {
        let json = Data(#"{"MediaContainer": {"Metadata": \#(metadata)}}"#.utf8)

        #expect(throws: DecodingError.self) {
            try JSONDecoder().decode(PlexDiscoverPersonResponse.self, from: json)
        }
    }
}
