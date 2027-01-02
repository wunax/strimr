import CoreGraphics
import Foundation

/// What a center click does while the tvOS player controls are hidden.
enum PlayerCenterClickResult: Equatable {
    /// A contextual action such as "Skip Intro" holds the focus and handles the click itself.
    case activateContextualAction
    case resumeFromPauseScreen
    case togglePlayPause
    case showControls

    static func resolve(
        setting: PlayerCenterClickAction,
        hasContextualAction: Bool,
        isPauseScreenPresented: Bool,
    ) -> PlayerCenterClickResult {
        if hasContextualAction {
            return .activateContextualAction
        }
        if isPauseScreenPresented {
            return .resumeFromPauseScreen
        }
        switch setting {
        case .playPause: return .togglePlayPause
        case .showControls: return .showControls
        }
    }
}

/// One finger on the touch surface of the remote, to tell a tap, a swipe and a press apart.
struct PlayerTouchContact {
    /// How long a finger rests before the controls come up. A tap shows them as it lifts.
    static let revealDelay: TimeInterval = 0.2
    /// In points of the screen, which the whole touch surface spans.
    private static let swipeDistance: CGFloat = 40
    /// The focus engine can send the move command of a swipe just after the finger lifts.
    private static let moveCommandLag: TimeInterval = 0.3

    private(set) var isTouching = false
    private var hasSwiped = false
    private var origin = CGPoint.zero
    private var translation = CGPoint.zero
    private var endedAt: Date?

    mutating func begin() {
        self = PlayerTouchContact()
        isTouching = true
    }

    /// `translation` is measured from where the finger landed.
    mutating func move(to translation: CGPoint) {
        self.translation = translation
        if hypot(translation.x - origin.x, translation.y - origin.y) > Self.swipeDistance {
            hasSwiped = true
        }
    }

    /// A press on the clickpad claims the next move command, and the finger has to travel again to swipe.
    mutating func press() {
        hasSwiped = false
        origin = translation
    }

    mutating func end(at date: Date) {
        isTouching = false
        endedAt = date
    }

    func isSwipe(at date: Date) -> Bool {
        guard hasSwiped else { return false }
        guard let endedAt else { return isTouching }
        return date.timeIntervalSince(endedAt) < Self.moveCommandLag
    }
}

/// A scrub on the tvOS timeline: it previews a position until a click commits it, and Back cancels it.
struct PlayerScrubSession {
    /// Presses closer together than this keep accelerating.
    static let accelerationWindow: TimeInterval = 0.4
    static let maximumMultiplier = 5

    private(set) var origin: Double?
    private var consecutiveMoves = 0
    private var lastMoveDate: Date?

    var isActive: Bool {
        origin != nil
    }

    /// Returns whether the scrub just started.
    mutating func begin(at position: Double) -> Bool {
        guard origin == nil else { return false }
        origin = position
        consecutiveMoves = 0
        lastMoveDate = nil
        return true
    }

    /// The position one press away, with presses in quick succession moving further each time.
    mutating func step(
        from position: Double,
        forward: Bool,
        stepSize: Double,
        upperBound: Double,
        at date: Date = Date(),
    ) -> Double {
        if let lastMoveDate, date.timeIntervalSince(lastMoveDate) > Self.accelerationWindow {
            consecutiveMoves = 0
        }
        lastMoveDate = date
        consecutiveMoves = min(consecutiveMoves + 1, Self.maximumMultiplier)
        let delta = stepSize * Double(consecutiveMoves)
        return forward ? min(upperBound, position + delta) : max(0, position - delta)
    }

    /// Ends the scrub so the previewed position applies. Returns whether a scrub was running.
    mutating func commit() -> Bool {
        defer { reset() }
        return origin != nil
    }

    /// Ends the scrub without applying it, and returns where it started.
    mutating func cancel() -> Double? {
        defer { reset() }
        return origin
    }

    private mutating func reset() {
        origin = nil
        consecutiveMoves = 0
        lastMoveDate = nil
    }
}

/// Turns a swipe on the touch surface into a share of the video: a slow finger places the playhead precisely, a fast
/// one covers ground.
struct PlayerSwipeScrub {
    /// Share of the video a slow swipe across the whole touch surface covers.
    private static let span = 0.06
    /// In widths of the touch surface per second. The gain grows between the two.
    private static let slowSpeed = 1.0
    private static let fastSpeed = 5.0
    private static let maximumGain = 5.0

    private var lastTranslation: Double

    init(translation: Double) {
        lastTranslation = translation
    }

    /// The share of the video covered since the last call. `translation` and `velocity` are in widths of the surface.
    mutating func advance(to translation: Double, velocity: Double) -> Double {
        defer { lastTranslation = translation }
        return (translation - lastTranslation) * Self.span * Self.gain(velocity: velocity)
    }

    private static func gain(velocity: Double) -> Double {
        let progress = (abs(velocity) - slowSpeed) / (fastSpeed - slowSpeed)
        return 1 + (maximumGain - 1) * min(max(progress, 0), 1)
    }
}

/// Fast forward or rewind started by holding left or right on the tvOS remote: the playhead runs on its own while
/// the video stays paused, until a click plays from there or Back returns to where it started.
struct PlayerAutoScroll: Equatable {
    static let maximumSpeed = 4
    /// Seconds of video covered per second, for each speed.
    private static let rates: [Double] = [8, 24, 64, 128]

    let origin: Double
    private(set) var isForward: Bool
    private(set) var speed = 1

    init(origin: Double, forward: Bool) {
        self.origin = origin
        isForward = forward
    }

    /// The same direction speeds up; the opposite one slows down, then turns around once at the slowest speed.
    mutating func press(forward: Bool) {
        if forward == isForward {
            speed = min(speed + 1, Self.maximumSpeed)
        } else if speed > 1 {
            speed -= 1
        } else {
            isForward = forward
        }
    }

    func advance(_ position: Double, by elapsed: Double, upperBound: Double) -> Double {
        let delta = Self.rates[speed - 1] * elapsed
        return min(max(isForward ? position + delta : position - delta, 0), upperBound)
    }
}
