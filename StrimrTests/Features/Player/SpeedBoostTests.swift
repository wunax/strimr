@testable import Strimr
import Testing

struct SpeedBoostTests {
    @Test func `only the first end gives back the rate that was playing`() {
        var boost = SpeedBoost()

        #expect(begin(&boost, over: 1.25))
        #expect(boost.rate == 2.0)
        #expect(boost.end() == 1.25)
        #expect(boost.rate == nil)
        #expect(boost.end() == nil)
    }

    @Test func `a repeated begin keeps the first rate to restore`() {
        var boost = SpeedBoost()
        _ = begin(&boost, over: 1.25)

        #expect(!begin(&boost, over: 1.5))
        #expect(boost.end() == 1.25)
    }

    @Test func `live, SharePlay and paused playback keep their rate`() {
        var boost = SpeedBoost()

        #expect(!begin(&boost, isLive: true))
        #expect(!begin(&boost, isSharePlay: true))
        #expect(!begin(&boost, isPaused: true))
        #expect(boost.rate == nil)
    }

    @Test func `a boost never slows playback down`() {
        var boost = SpeedBoost()

        #expect(!begin(&boost, at: 1.5, over: 1.75))
    }

    private func begin(
        _ boost: inout SpeedBoost,
        at rate: Float = 2.0,
        over currentRate: Float = 1.0,
        isPaused: Bool = false,
        isLive: Bool = false,
        isSharePlay: Bool = false,
    ) -> Bool {
        boost.begin(at: rate, over: currentRate, isPaused: isPaused, isLive: isLive, isSharePlay: isSharePlay)
    }
}
