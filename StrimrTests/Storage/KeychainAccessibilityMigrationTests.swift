import Foundation
@testable import Strimr
import Testing

struct KeychainAccessibilityMigrationTests {
    private struct MigrationError: Error {}

    @Test func `migrates only once`() throws {
        let defaults = try #require(UserDefaults(suiteName: "KeychainAccessibilityMigrationTests.\(UUID().uuidString)"))
        var runs = 0
        let migration = KeychainAccessibilityMigration(defaults: defaults) { runs += 1 }

        migration.runIfNeeded()
        migration.runIfNeeded()

        #expect(runs == 1)
    }

    @Test func `retries at the next launch after a failure`() throws {
        let defaults = try #require(UserDefaults(suiteName: "KeychainAccessibilityMigrationTests.\(UUID().uuidString)"))
        var runs = 0

        KeychainAccessibilityMigration(defaults: defaults) {
            runs += 1
            throw MigrationError()
        }.runIfNeeded()
        KeychainAccessibilityMigration(defaults: defaults) { runs += 1 }.runIfNeeded()

        #expect(runs == 2)
        #expect(defaults.bool(forKey: KeychainAccessibilityMigration.completedKey))
    }
}
