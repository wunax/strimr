import Foundation
import Observation

/// Edits one title's rating. A change is written once the user paused for `debounce`, so quick corrections make a
/// single write; closing the control writes right away what is still pending.
@MainActor
@Observable
final class RatingEditor: Identifiable {
    /// Returns false when the write failed.
    typealias Commit = @MainActor (_ rating: UserRating?) async -> Bool

    let item: MediaItem
    /// Half stars, 0 when unrated.
    private(set) var value: Int

    /// The value last sent, or about to be.
    @ObservationIgnored private var committedValue: Int
    /// The value the server last kept, which a failed write falls back to.
    @ObservationIgnored private var confirmedValue: Int
    @ObservationIgnored private let debounce: Duration
    @ObservationIgnored private let onChange: (UserRating?) -> Void
    @ObservationIgnored private let commit: Commit
    @ObservationIgnored private var pendingWrite: Task<Void, Never>?
    @ObservationIgnored private var lastWrite: Task<Void, Never>?

    var id: MediaIdentity {
        item.identity
    }

    var rating: UserRating? {
        UserRating(value: value)
    }

    /// `onChange` receives each value shown, including the one a failed write falls back to; `commit` writes it.
    init(
        item: MediaItem,
        rating: UserRating?,
        debounce: Duration = .milliseconds(600),
        onChange: @escaping (UserRating?) -> Void = { _ in },
        commit: @escaping Commit,
    ) {
        self.item = item
        value = rating?.value ?? 0
        committedValue = rating?.value ?? 0
        confirmedValue = rating?.value ?? 0
        self.debounce = debounce
        self.onChange = onChange
        self.commit = commit
    }

    func set(_ newValue: Int) {
        let clamped = min(max(newValue, 0), UserRating.range.upperBound)
        guard clamped != value else { return }
        value = clamped
        onChange(rating)
        pendingWrite?.cancel()
        let debounce = debounce
        pendingWrite = Task { [weak self] in
            try? await Task.sleep(for: debounce)
            guard !Task.isCancelled else { return }
            self?.write()
        }
    }

    func increment() {
        set(value + 1)
    }

    func decrement() {
        set(value - 1)
    }

    func clear() {
        set(0)
    }

    /// Writes what is still pending, when the control closes.
    func finish() {
        pendingWrite?.cancel()
        pendingWrite = nil
        write()
    }

    /// Waits for the writes started so far.
    func waitForWrites() async {
        await lastWrite?.value
    }

    private func write() {
        guard value != committedValue else { return }
        let target = value
        committedValue = target
        let earlier = lastWrite
        // Writes go out in order, so a slow one never lands after a later change. The task keeps the editor alive
        // after the control closed, so a failure still reaches `onChange`.
        lastWrite = Task { [commit] in
            await earlier?.value
            if await commit(UserRating(value: target)) {
                confirmedValue = target
                return
            }
            // An earlier write may have failed too, so fall back to what the server kept, not to the value before
            // this write. A change made since then goes out on its own.
            guard committedValue == target else { return }
            committedValue = confirmedValue
            if value == target {
                value = confirmedValue
                onChange(rating)
            }
        }
    }
}
