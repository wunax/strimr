import Foundation
import Observation
#if os(tvOS)
    import TVServices
#endif

/// Remembers an app profile in storage scoped by tvOS to the current Apple TV user.
/// Apple deliberately doesn't expose that user's display name, so the association is configured in their session.
@MainActor
@Observable
final class CurrentUserProfilePreferenceStore {
    static let storageKey = "strimr.currentAppleTVUser.profile.v1"

    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let shouldStorePreferences: () -> Bool

    init(userDefaults: UserDefaults, shouldStorePreferences: @escaping () -> Bool) {
        defaults = userDefaults
        self.shouldStorePreferences = shouldStorePreferences
    }

    #if os(tvOS)
        convenience init(userDefaults: UserDefaults = .standard) {
            let userManager = TVUserManager()
            self.init(userDefaults: userDefaults) {
                userManager.shouldStorePreferencesForCurrentUser
            }
        }
    #endif

    var canRememberProfile: Bool {
        shouldStorePreferences()
    }

    var preferredProfileID: String? {
        guard canRememberProfile else { return nil }
        return defaults.string(forKey: Self.storageKey)
    }

    func remember(profileID: String) {
        guard canRememberProfile else { return }
        defaults.set(profileID, forKey: Self.storageKey)
    }

    func forgetProfile() {
        defaults.removeObject(forKey: Self.storageKey)
    }
}
