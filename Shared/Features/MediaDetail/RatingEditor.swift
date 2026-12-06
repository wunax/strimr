import Foundation
import Observation

/// The rating writes of one title, shared by the editors opened on it one after another, so a closed editor's write
/// never lands after a newer one.
@MainActor
final class RatingWrites {
    /// The value the server last kept, which a failed write falls back to.
    fileprivate(set) var confirmedValue: Int
    fileprivate var lastWrite: Task<Void, Never>?
    fileprivate var latestGeneration = 0
    private(set) var unfinishedCount = 0

    init(confirmed rating: UserRating?) {
        confirmedValue = rating?.value ?? 0
    }

    var isBusy: Bool {
        unfinishedCount > 0
    }

    fileprivate func start() -> Int {
        unfinishedCount += 1
        latestGeneration += 1
        return latestGeneration
    }

    fileprivate func end() {
        unfinishedCount -= 1
    }
}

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
    @ObservationIgnored private let writes: RatingWrites
    @ObservationIgnored private let debounce: Duration
    @ObservationIgnored private let onChange: (UserRating?) -> Void
    @ObservationIgnored private let commit: Commit
    @ObservationIgnored private var pendingWrite: Task<Void, Never>?

    var id: MediaIdentity {
        item.identity
    }

    var rating: UserRating? {
        UserRating(value: value)
    }

    /// `onChange` receives each value shown, including the one a failed write falls back to; `commit` writes it.
    /// `writes` carries the writes of an earlier editor of the same title that may not have finished.
    init(
        item: MediaItem,
        rating: UserRating?,
        writes: RatingWrites? = nil,
        debounce: Duration = .milliseconds(600),
        onChange: @escaping (UserRating?) -> Void = { _ in },
        commit: @escaping Commit,
    ) {
        self.item = item
        value = rating?.value ?? 0
        committedValue = rating?.value ?? 0
        self.writes = writes ?? RatingWrites(confirmed: rating)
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
        await writes.lastWrite?.value
    }

    private func write() {
        guard value != committedValue else { return }
        let target = value
        committedValue = target
        let writes = writes
        let generation = writes.start()
        let earlier = writes.lastWrite
        // Writes go out in order, so a slow one never lands after a later change. The task keeps the editor alive
        // after the control closed, so a failure still reaches `onChange`.
        writes.lastWrite = Task { [commit] in
            await earlier?.value
            defer { writes.end() }
            if await commit(UserRating(value: target)) {
                writes.confirmedValue = target
                return
            }
            // Only the latest write falls back, and to what the server kept: an earlier one may have failed too.
            guard writes.latestGeneration == generation else { return }
            committedValue = writes.confirmedValue
            if value == target {
                value = writes.confirmedValue
                onChange(rating)
            }
        }
    }
}
