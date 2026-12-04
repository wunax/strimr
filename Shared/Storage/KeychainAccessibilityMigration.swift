import Foundation
#if os(iOS)
    import UIKit
#endif

/// Moves the Keychain items written before they were made readable while the device is locked, once.
struct KeychainAccessibilityMigration {
    static let completedKey = "strimr.keychain.accessibleAfterFirstUnlock.v1"

    let defaults: UserDefaults
    let migrate: () throws -> Void

    func runIfNeeded() {
        guard !defaults.bool(forKey: Self.completedKey) else { return }
        do {
            try migrate()
            defaults.set(true, forKey: Self.completedKey)
        } catch {
            ErrorReporter.capture(error)
        }
    }
}

#if os(iOS)
    enum ProtectedData {
        /// The system can launch the app in the background while the device is locked, when the Keychain refuses
        /// items that are not yet accessible after first unlock.
        @MainActor
        static func waitUntilAvailable() async {
            let notifications = NotificationCenter.default.notifications(
                named: UIApplication.protectedDataDidBecomeAvailableNotification,
            )
            guard !UIApplication.shared.isProtectedDataAvailable else { return }
            for await _ in notifications {
                return
            }
        }
    }
#endif
