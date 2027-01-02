import Foundation
@testable import Strimr
import Testing

struct PersonDetailsTests {
    private func day(_ value: String) throws -> CalendarDay {
        try #require(CalendarDay(iso8601: value))
    }

    @Test(arguments: [
        ("1969-01-18", "2026-01-17", 56),
        ("1969-01-18", "2026-01-18", 57),
        ("1969-01-18", "2026-12-30", 57),
        // February 29 has its anniversary on March 1 of the other years.
        ("2000-02-29", "2026-02-28", 25),
        ("2000-02-29", "2026-03-01", 26),
    ])
    func `the age changes on the birthday`(birth: String, today: String, age: Int) throws {
        let details = try #require(try PersonDetails(birthDate: day(birth)))

        #expect(try details.age(on: day(today)) == age)
    }

    @Test func `a dead person keeps the age at death`() throws {
        let details = try #require(try PersonDetails(birthDate: day("1955-11-30"), deathDate: day("2022-11-10")))

        #expect(try details.age(on: day("2026-12-30")) == 66)
    }

    @Test func `implausible dates give no age`() throws {
        let unknownDeath = try #require(try PersonDetails(birthDate: day("1870-05-01")))
        let swapped = try #require(try PersonDetails(birthDate: day("2022-11-10"), deathDate: day("1955-11-30")))

        #expect(try unknownDeath.age(on: day("2026-12-30")) == nil)
        #expect(try swapped.age(on: day("2026-12-30")) == nil)
    }

    @Test(arguments: ["", "1969", "1969-13-01", "1969-02-30", "18.01.1969", "0000-00-00"])
    func `an invalid day is no day`(value: String) {
        #expect(CalendarDay(iso8601: value) == nil)
    }

    @Test(arguments: [(1, "Décès : 2000 (1 an)"), (66, "Décès : 2000 (66 ans)")])
    func `French counts the years of a dead person`(age: Int, expected: String) throws {
        let french = try #require(Bundle.main.path(forResource: "fr", ofType: "lproj").flatMap(Bundle.init(path:)))
        let key: String.LocalizationValue = "person.detail.died.dateAndAge \("2000") \(age)"

        #expect(String(localized: key, bundle: french, locale: Locale(identifier: "fr")) == expected)
    }

    @Test func `details without content are no details`() {
        #expect(PersonDetails(biography: " \n", birthPlace: "") == nil)
    }

    @Test(arguments: [
        ("https://www.instagram.com/example", PersonSocialNetwork.instagram),
        ("http://x.com/example", .twitter),
        ("https://m.facebook.com/example", .facebook),
    ])
    func `a profile address names its network`(address: String, network: PersonSocialNetwork) {
        #expect(PersonSocialLink(address: address)?.network == network)
    }

    @Test(arguments: [
        "javascript:alert(1)", "strimr://instagram.com/example", "https://example.com/instagram.com",
        "https://notinstagram.com/example", "example",
    ])
    func `other addresses are no profile`(address: String) {
        #expect(PersonSocialLink(address: address) == nil)
    }
}
