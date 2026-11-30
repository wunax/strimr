import Foundation
@testable import Strimr
import Testing

struct UserRatingTests {
    @Test(arguments: [nil, 0, -3, .nan, .infinity] as [Double?])
    func `a missing or empty server value is no rating`(serverValue: Double?) {
        #expect(UserRating(serverValue: serverValue) == nil)
    }

    @Test func `a server value is rounded to the nearest half star`() {
        #expect(UserRating(serverValue: 7)?.value == 7)
        #expect(UserRating(serverValue: 7.4)?.value == 7)
        #expect(UserRating(serverValue: 7.5)?.value == 8)
    }

    @Test func `a server value is kept within five stars`() {
        #expect(UserRating(serverValue: 12)?.value == 10)
        #expect(UserRating(serverValue: 0.2)?.value == 1)
        #expect(UserRating(serverValue: 1e20)?.value == 10)
    }

    @Test func `stars and server value follow the half stars`() throws {
        let rating = try #require(UserRating(value: 7))

        #expect(rating.stars == 3.5)
        #expect(rating.serverValue == 7)
    }

    @Test func `a value outside the scale is no rating`() {
        #expect(UserRating(value: 0) == nil)
        #expect(UserRating(value: 11) == nil)
    }
}
