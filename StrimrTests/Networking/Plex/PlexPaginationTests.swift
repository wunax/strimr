import Foundation
@testable import Strimr
import Testing

struct PlexPaginationTests {
    private func container(ratingKeys: Range<Int>, totalSize: Int?) throws -> PlexItemMediaContainer {
        let metadata = ratingKeys
            .map {
                #"{"ratingKey":"\#($0)","key":"/library/collections/\#($0)/children","guid":"collection://\#($0)","type":"collection","title":"Collection \#($0)"}"#
            }
        let total = totalSize.map { #","totalSize":\#($0)"# } ?? ""
        let json = #"{"MediaContainer":{"size":\#(ratingKeys.count)\#(total),"Metadata":[\#(metadata.joined(separator: ","))]}}"#
        return try JSONDecoder().decode(PlexItemMediaContainer.self, from: Data(json.utf8))
    }

    @Test func `reads every page until the total size is reached`() async throws {
        var starts: [Int] = []
        let items = try await PlexPagination.allPages(size: 20) { pagination in
            starts.append(pagination.start)
            let end = min(pagination.start + pagination.size, 45)
            return try container(ratingKeys: pagination.start ..< end, totalSize: 45)
        }

        #expect(starts == [0, 20, 40])
        #expect(items.map(\.ratingKey) == (0 ..< 45).map(String.init))
    }

    @Test func `stops after the first page without a total size`() async throws {
        var requestCount = 0
        let items = try await PlexPagination.allPages(size: 20) { _ in
            requestCount += 1
            return try container(ratingKeys: 0 ..< 20, totalSize: nil)
        }

        #expect(requestCount == 1)
        #expect(items.count == 20)
    }
}
