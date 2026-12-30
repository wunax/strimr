import CoreGraphics
import Foundation
@testable import Strimr
import Testing

struct PlayerRemoteGesturesTests {
    @Test func `center click follows the setting while nothing else claims it`() {
        #expect(resolve(.playPause) == .togglePlayPause)
        #expect(resolve(.showControls) == .showControls)
    }

    @Test func `contextual action takes the click before the setting and the pause screen`() {
        #expect(resolve(.playPause, contextual: true, pauseScreen: true) == .activateContextualAction)
        #expect(resolve(.showControls, contextual: true) == .activateContextualAction)
    }

    @Test func `center click on the pause screen resumes whatever the setting`() {
        #expect(resolve(.playPause, pauseScreen: true) == .resumeFromPauseScreen)
        #expect(resolve(.showControls, pauseScreen: true) == .resumeFromPauseScreen)
    }

    @Test func `cancelling a scrub returns where it started`() {
        var session = PlayerScrubSession()
        let started = session.begin(at: 120)
        _ = session.step(from: 120, forward: true, stepSize: 10, upperBound: 600)
        let origin = session.cancel()

        #expect(started)
        #expect(origin == 120)
        #expect(!session.isActive)
    }

    @Test func `committing a scrub keeps the previewed position`() {
        var session = PlayerScrubSession()
        _ = session.begin(at: 120)
        let target = session.step(from: 120, forward: true, stepSize: 10, upperBound: 600)
        let committed = session.commit()
        let originAfterCommit = session.cancel()

        #expect(committed)
        #expect(target == 130)
        #expect(originAfterCommit == nil)
    }

    @Test func `a running scrub keeps its origin`() {
        var session = PlayerScrubSession()
        let first = session.begin(at: 120)
        let second = session.begin(at: 300)

        #expect(first)
        #expect(!second)
        #expect(session.origin == 120)
    }

    @Test func `quick presses accelerate up to five steps and slow ones start over`() {
        var session = PlayerScrubSession()
        _ = session.begin(at: 0)
        let start = Date(timeIntervalSinceReferenceDate: 0)
        var position = 0.0
        var deltas: [Double] = []
        for press in 0 ..< 7 {
            let next = session.step(
                from: position, forward: true, stepSize: 10, upperBound: 10000,
                at: start.addingTimeInterval(Double(press) * 0.1),
            )
            deltas.append(next - position)
            position = next
        }
        #expect(deltas == [10, 20, 30, 40, 50, 50, 50])

        let afterPause = session.step(
            from: position, forward: false, stepSize: 10, upperBound: 10000, at: start.addingTimeInterval(5),
        )
        #expect(position - afterPause == 10)
    }

    @Test func `steps stay within the video`() {
        var session = PlayerScrubSession()
        _ = session.begin(at: 5)
        let backward = session.step(from: 5, forward: false, stepSize: 10, upperBound: 600)
        let forward = session.step(from: 595, forward: true, stepSize: 10, upperBound: 600)

        #expect(backward == 0)
        #expect(forward == 600)
    }

    private func resolve(
        _ setting: PlayerCenterClickAction,
        contextual: Bool = false,
        pauseScreen: Bool = false,
    ) -> PlayerCenterClickResult {
        PlayerCenterClickResult.resolve(
            setting: setting,
            hasContextualAction: contextual,
            isPauseScreenPresented: pauseScreen,
        )
    }
}

struct PlayerSwipeScrubTests {
    @Test func `a slow swipe across the surface covers a small share of the video`() {
        var swipe = PlayerSwipeScrub(translation: 0)

        let half = swipe.advance(to: 0.5, velocity: 0.5)
        let rest = swipe.advance(to: 1, velocity: 0.5)

        #expect(abs(half + rest - 0.06) < 0.0001)
    }

    @Test func `a faster swipe covers more of the video up to a limit`() {
        func share(velocity: Double) -> Double {
            var swipe = PlayerSwipeScrub(translation: 0)
            return swipe.advance(to: 0.5, velocity: velocity)
        }

        #expect(share(velocity: 3) > share(velocity: 1))
        #expect(abs(share(velocity: 5) - 0.15) < 0.0001)
        #expect(share(velocity: 50) == share(velocity: 5))
    }

    @Test func `swiping back moves backward`() {
        var swipe = PlayerSwipeScrub(translation: 0.5)

        #expect(swipe.advance(to: 0.2, velocity: -5) < 0)
    }
}

struct PlayerTouchContactTests {
    private let start = Date(timeIntervalSinceReferenceDate: 0)

    @Test func `a resting finger is not a swipe`() {
        var contact = PlayerTouchContact()
        contact.begin()
        contact.move(to: CGPoint(x: 12, y: -8))

        #expect(contact.isTouching)
        #expect(!contact.isSwipe(at: start))
    }

    @Test func `the move command of a swipe can arrive just after the finger lifts`() {
        var contact = PlayerTouchContact()
        contact.begin()
        contact.move(to: CGPoint(x: 300, y: 0))
        #expect(contact.isSwipe(at: start))

        contact.end(at: start)
        #expect(contact.isSwipe(at: start.addingTimeInterval(0.1)))
        #expect(!contact.isSwipe(at: start.addingTimeInterval(1)))
    }

    @Test func `a press after a swipe is a press until the finger travels again`() {
        var contact = PlayerTouchContact()
        contact.begin()
        contact.move(to: CGPoint(x: 300, y: 0))
        contact.press()
        #expect(!contact.isSwipe(at: start))

        contact.move(to: CGPoint(x: 310, y: 0))
        #expect(!contact.isSwipe(at: start))
        contact.move(to: CGPoint(x: 400, y: 0))
        #expect(contact.isSwipe(at: start))
    }

    @Test func `a new touch forgets the last swipe`() {
        var contact = PlayerTouchContact()
        contact.begin()
        contact.move(to: CGPoint(x: 300, y: 0))
        contact.end(at: start)
        contact.begin()

        #expect(!contact.isSwipe(at: start))
    }

    @Test func `a remote without a touch surface never swipes`() {
        var contact = PlayerTouchContact()
        contact.press()

        #expect(!contact.isTouching)
        #expect(!contact.isSwipe(at: start))
    }
}

struct PlayerAutoScrollTests {
    @Test func `pressing the same direction speeds up to the maximum`() {
        var scroll = PlayerAutoScroll(origin: 100, forward: true)
        for _ in 0 ..< 6 {
            scroll.press(forward: true)
        }

        #expect(scroll.speed == PlayerAutoScroll.maximumSpeed)
        #expect(scroll.isForward)
    }

    @Test func `pressing the opposite direction slows down then turns around`() {
        var scroll = PlayerAutoScroll(origin: 100, forward: true)
        scroll.press(forward: true)
        scroll.press(forward: false)
        #expect(scroll.speed == 1)
        #expect(scroll.isForward)

        scroll.press(forward: false)
        #expect(scroll.speed == 1)
        #expect(!scroll.isForward)
    }

    @Test func `advancing stays within the video`() {
        let forward = PlayerAutoScroll(origin: 0, forward: true)
        let backward = PlayerAutoScroll(origin: 0, forward: false)

        #expect(forward.advance(100, by: 1, upperBound: 600) > 100)
        #expect(forward.advance(595, by: 10, upperBound: 600) == 600)
        #expect(backward.advance(100, by: 1, upperBound: 600) < 100)
        #expect(backward.advance(5, by: 10, upperBound: 600) == 0)
    }

    @Test func `faster speeds cover more video`() {
        var scroll = PlayerAutoScroll(origin: 0, forward: true)
        let slow = scroll.advance(0, by: 1, upperBound: 10000)
        scroll.press(forward: true)

        #expect(scroll.advance(0, by: 1, upperBound: 10000) > slow)
    }
}
