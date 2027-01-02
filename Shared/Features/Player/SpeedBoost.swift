/// A faster rate that lasts as long as the player is held, then gives way to the rate that was playing.
struct SpeedBoost {
    private var active: (rate: Float, restoredRate: Float)?

    var rate: Float? {
        active?.rate
    }

    /// Live streams cannot play faster than real time, and SharePlay takes the group's rate.
    mutating func begin(
        at rate: Float,
        over currentRate: Float,
        isPaused: Bool,
        isLive: Bool,
        isSharePlay: Bool,
    ) -> Bool {
        guard active == nil, !isPaused, !isLive, !isSharePlay, rate > currentRate else { return false }
        active = (rate, currentRate)
        return true
    }

    mutating func end() -> Float? {
        defer { active = nil }
        return active?.restoredRate
    }
}
