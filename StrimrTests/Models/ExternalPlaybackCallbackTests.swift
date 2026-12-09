import Foundation
@testable import Strimr
import Testing

struct ExternalPlaybackCallbackTests {
    private let item = MediaIdentity(server: ServerIdentity(provider: .jellyfin, id: "server-1"), itemID: "item-1")

    private func callbackURL(duration: TimeInterval? = 3600) -> URL {
        ExternalPlaybackCallback.url(for: ExternalPlaybackTarget(
            url: URL(string: "http://host/video")!,
            title: "",
            item: item,
            duration: duration,
        ))
    }

    private func appending(_ query: String, to url: URL) throws -> URL {
        try #require(URL(string: "\(url.absoluteString)&\(query)"))
    }

    @Test func `callback URL carries the item and duration`() {
        #expect(callbackURL().absoluteString ==
            "strimr://x-callback-url/playbackDidFinish?server=jellyfin:server-1&item=item-1&duration=3600")
        #expect(callbackURL(duration: nil).absoluteString ==
            "strimr://x-callback-url/playbackDidFinish?server=jellyfin:server-1&item=item-1")
    }

    @Test func `reads the position and progress appended on success`() throws {
        let url = try appending(
            "lastPlayedUrl=http%3A%2F%2Fhost%2Fvideo&position=1200&progress=0.3333",
            to: callbackURL(),
        )

        #expect(ExternalPlaybackCallback(url: url) == ExternalPlaybackCallback(
            item: item,
            duration: 3600,
            outcome: .finished(position: 1200, progress: 0.3333),
        ))
    }

    private func partCallbackURL() -> URL {
        var target = ExternalPlaybackTarget(
            url: URL(string: "http://host/video")!,
            title: "",
            item: item,
            duration: 7800,
        )
        target.part = ExternalPlaybackPart(offset: 3900, duration: 3900)
        return ExternalPlaybackCallback.url(for: target)
    }

    @Test func `places a position in a part of a split version on the item's timeline`() throws {
        let url = try appending("position=1200&progress=0.3077", to: partCallbackURL())

        #expect(ExternalPlaybackCallback(url: url)?.outcome == .finished(position: 5100, progress: nil))
    }

    @Test func `the end of the first part of a split version does not mark the item watched`() throws {
        let callback = try #require(ExternalPlaybackCallback(url: appending(
            "progress=1",
            to: ExternalPlaybackCallback.url(for: {
                var target = ExternalPlaybackTarget(
                    url: URL(string: "http://host/video")!,
                    title: "",
                    item: item,
                    duration: 7800,
                )
                target.part = ExternalPlaybackPart(offset: 0, duration: 3900)
                return target
            }()),
        )))

        #expect(callback.progressUpdate == .position(3900, duration: 7800))
    }

    @Test func `a player closed at once on a later part keeps the resume point`() throws {
        let callback = try #require(ExternalPlaybackCallback(url: appending("position=0", to: partCallbackURL())))

        #expect(callback.progressUpdate == nil)
    }

    @Test func `the end of the last part of a split version marks the item watched`() throws {
        let callback = try #require(ExternalPlaybackCallback(url: appending("position=3890", to: partCallbackURL())))

        #expect(callback.progressUpdate == .watched)
    }

    @Test func `a callback without parameters is a finish without progress`() {
        #expect(ExternalPlaybackCallback(url: callbackURL())?.outcome == .finished(position: nil, progress: nil))
    }

    @Test func `reads the error appended on failure`() throws {
        let url = try appending("errorCode=100&errorMessage=Unsupported%20content", to: callbackURL())

        #expect(ExternalPlaybackCallback(url: url)?.outcome == .failed(message: "Unsupported content"))
    }

    @Test func `an error code alone is a failure without message`() throws {
        let url = try appending("errorCode=400", to: callbackURL())

        #expect(ExternalPlaybackCallback(url: url)?.outcome == .failed(message: nil))
    }

    @Test func `a callback without the item still parses`() throws {
        let callback = try ExternalPlaybackCallback(url: #require(URL(
            string: "strimr://x-callback-url/playbackDidFinish?position=10",
        )))

        #expect(callback?.item == nil)
        #expect(callback?.outcome == .finished(position: 10, progress: nil))
    }

    @Test func `other Strimr links are not callbacks`() throws {
        #expect(try ExternalPlaybackCallback(url: #require(URL(string: "strimr://play/123?type=movie"))) == nil)
        #expect(try ExternalPlaybackCallback(url: #require(URL(string: "other://x-callback-url/playbackDidFinish"))) ==
            nil)
    }
}
