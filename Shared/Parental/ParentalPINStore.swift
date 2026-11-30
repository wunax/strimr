import Foundation
import Observation

/// The app-wide parental PIN, which guards leaving a child profile, its settings and its restrictions. It lives in
/// the Keychain, salted and hashed like profile PINs, with the failed attempts so restarting the app does not lift a
/// lockout.
@MainActor
@Observable
final class ParentalPINStore {
    enum Verification: Equatable {
        case accepted
        case rejected
        /// Too many failed attempts: the PIN cannot be tried before this date.
        case locked(until: Date)
    }

    private struct Attempts: Codable, Equatable {
        var failures = 0
        var lockedUntil: Date?
    }

    /// Delays after the 5th, 6th, 7th and every later failure.
    static let lockoutDelays: [TimeInterval] = [30, 60, 5 * 60, 15 * 60]
    static let allowedFailures = 5

    private static let pinKey = "parental.pin"
    private static let attemptsKey = "parental.attempts"

    @ObservationIgnored private let secureStore: any SecureStore
    @ObservationIgnored private let now: () -> Date
    /// The last attempts, so a lockout holds for the session even when the Keychain write fails.
    @ObservationIgnored private var attempts: Attempts?
    private(set) var hasPIN: Bool

    init(secureStore: any SecureStore, now: @escaping () -> Date = Date.init) {
        self.secureStore = secureStore
        self.now = now
        hasPIN = (try? secureStore.string(forKey: Self.pinKey)) != nil
    }

    /// Either the new PIN is stored with its attempts reset, or the previous PIN stays in place.
    func setPIN(_ pin: String) throws {
        let previous = try secureStore.string(forKey: Self.pinKey)
        let data = try JSONEncoder().encode(LocalProfilePIN(pin: pin))
        try secureStore.setString(String(decoding: data, as: UTF8.self), forKey: Self.pinKey)
        do {
            try saveAttempts(Attempts())
        } catch {
            if let previous {
                try? secureStore.setString(previous, forKey: Self.pinKey)
            } else {
                try? secureStore.deleteValue(forKey: Self.pinKey)
            }
            throw error
        }
        hasPIN = true
    }

    func removePIN() throws {
        try secureStore.deleteValue(forKey: Self.pinKey)
        try secureStore.deleteValue(forKey: Self.attemptsKey)
        attempts = nil
        hasPIN = false
    }

    func verify(_ pin: String) -> Verification {
        var attempts = loadAttempts()
        if let lockedUntil = attempts.lockedUntil, lockedUntil > now() {
            return .locked(until: lockedUntil)
        }
        guard let stored = storedPIN() else { return .rejected }
        if stored.verify(pin) {
            do {
                try saveAttempts(Attempts())
            } catch {
                ErrorReporter.capture(error)
            }
            return .accepted
        }
        attempts.failures += 1
        attempts.lockedUntil = nil
        if attempts.failures >= Self.allowedFailures {
            let step = min(attempts.failures - Self.allowedFailures, Self.lockoutDelays.count - 1)
            attempts.lockedUntil = now().addingTimeInterval(Self.lockoutDelays[step])
        }
        do {
            try saveAttempts(attempts)
        } catch {
            ErrorReporter.capture(error)
        }
        if let lockedUntil = attempts.lockedUntil {
            return .locked(until: lockedUntil)
        }
        return .rejected
    }

    private func storedPIN() -> LocalProfilePIN? {
        do {
            guard let value = try secureStore.string(forKey: Self.pinKey) else { return nil }
            return try JSONDecoder().decode(LocalProfilePIN.self, from: Data(value.utf8))
        } catch {
            ErrorReporter.capture(error)
            return nil
        }
    }

    private func loadAttempts() -> Attempts {
        if let attempts {
            return attempts
        }
        guard let value = try? secureStore.string(forKey: Self.attemptsKey) else { return Attempts() }
        return (try? JSONDecoder().decode(Attempts.self, from: Data(value.utf8))) ?? Attempts()
    }

    private func saveAttempts(_ attempts: Attempts) throws {
        self.attempts = attempts
        let data = try JSONEncoder().encode(attempts)
        try secureStore.setString(String(decoding: data, as: UTF8.self), forKey: Self.attemptsKey)
    }
}

/// Keeps secrets in memory, for the demo mode and the tests.
final class InMemorySecureStore: SecureStore {
    private var values: [String: String] = [:]

    func string(forKey key: String) throws -> String? {
        values[key]
    }

    func setString(_ value: String, forKey key: String) throws {
        values[key] = value
    }

    func deleteValue(forKey key: String) throws {
        values[key] = nil
    }
}
