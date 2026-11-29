import Foundation
@testable import Strimr
import Testing

@MainActor
struct ParentalPINStoreTests {
    private final class Clock {
        var now = Date(timeIntervalSince1970: 1_000_000)
    }

    /// Refuses to write the attempts record once `failsAttempts` is set.
    private final class FailingStore: SecureStore {
        let base = InMemorySecureStore()
        var failsAttempts = false

        func string(forKey key: String) throws -> String? {
            try base.string(forKey: key)
        }

        func setString(_ value: String, forKey key: String) throws {
            if failsAttempts, key == "parental.attempts" {
                throw URLError(.cannotWriteToFile)
            }
            try base.setString(value, forKey: key)
        }

        func deleteValue(forKey key: String) throws {
            try base.deleteValue(forKey: key)
        }
    }

    @Test func `the PIN is stored hashed and verified`() throws {
        let secureStore = InMemorySecureStore()
        let store = ParentalPINStore(secureStore: secureStore)
        #expect(!store.hasPIN)

        try store.setPIN("1234")

        #expect(store.hasPIN)
        #expect(store.verify("1234") == .accepted)
        #expect(store.verify("0000") == .rejected)
        #expect(try secureStore.string(forKey: "parental.pin")?.contains("1234") == false)
        #expect(ParentalPINStore(secureStore: secureStore).hasPIN)
    }

    @Test func `repeated failures lock the PIN for longer each time`() throws {
        let clock = Clock()
        let store = ParentalPINStore(secureStore: InMemorySecureStore()) { clock.now }
        try store.setPIN("1234")

        for _ in 1 ..< ParentalPINStore.allowedFailures {
            #expect(store.verify("0000") == .rejected)
        }
        #expect(store.verify("0000") == .locked(until: clock.now.addingTimeInterval(30)))
        #expect(store.verify("1234") == .locked(until: clock.now.addingTimeInterval(30)))

        clock.now = clock.now.addingTimeInterval(31)
        #expect(store.verify("0000") == .locked(until: clock.now.addingTimeInterval(60)))

        clock.now = clock.now.addingTimeInterval(61)
        #expect(store.verify("1234") == .accepted)
        #expect(store.verify("0000") == .rejected)
    }

    @Test func `a lockout survives a new store`() throws {
        let clock = Clock()
        let secureStore = InMemorySecureStore()
        let store = ParentalPINStore(secureStore: secureStore) { clock.now }
        try store.setPIN("1234")
        for _ in 0 ..< ParentalPINStore.allowedFailures {
            _ = store.verify("0000")
        }

        let reopened = ParentalPINStore(secureStore: secureStore) { clock.now }

        #expect(reopened.verify("1234") == .locked(until: clock.now.addingTimeInterval(30)))
    }

    @Test func `defining a new PIN clears the failures`() throws {
        let clock = Clock()
        let store = ParentalPINStore(secureStore: InMemorySecureStore()) { clock.now }
        try store.setPIN("1234")
        for _ in 0 ..< ParentalPINStore.allowedFailures {
            _ = store.verify("0000")
        }

        try store.setPIN("5678")

        #expect(store.verify("5678") == .accepted)
    }

    @Test func `a failed save keeps the previous PIN`() throws {
        let secureStore = FailingStore()
        let store = ParentalPINStore(secureStore: secureStore)
        try store.setPIN("1234")
        secureStore.failsAttempts = true

        #expect(throws: (any Error).self) { try store.setPIN("5678") }

        #expect(store.verify("1234") == .accepted)
        #expect(ParentalPINStore(secureStore: secureStore).verify("5678") == .rejected)
    }

    @Test func `a lockout holds when the attempts cannot be saved`() throws {
        let clock = Clock()
        let secureStore = FailingStore()
        let store = ParentalPINStore(secureStore: secureStore) { clock.now }
        try store.setPIN("1234")
        secureStore.failsAttempts = true
        for _ in 0 ..< ParentalPINStore.allowedFailures {
            _ = store.verify("0000")
        }

        #expect(store.verify("1234") == .locked(until: clock.now.addingTimeInterval(30)))
    }
}
