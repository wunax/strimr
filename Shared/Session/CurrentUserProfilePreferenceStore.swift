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
    static let optOutKey = "strimr.currentAppleTVUser.profile.optOut.v1"

    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let shouldStorePreferences: () -> Bool
    private var preferenceRevision = 0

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
        _ = preferenceRevision
        guard canRememberProfile, !isOptedOut else { return nil }
        return defaults.string(forKey: Self.storageKey)
    }

    var isOptedOut: Bool {
        defaults.bool(forKey: Self.optOutKey)
    }

    func remember(profileID: String) {
        guard canRememberProfile, !isOptedOut else { return }
        defaults.set(profileID, forKey: Self.storageKey)
        preferenceRevision &+= 1
    }

    func optIn(profileID: String) {
        guard canRememberProfile else { return }
        defaults.removeObject(forKey: Self.optOutKey)
        defaults.set(profileID, forKey: Self.storageKey)
        preferenceRevision &+= 1
    }

    func optOut() {
        defaults.removeObject(forKey: Self.storageKey)
        defaults.set(true, forKey: Self.optOutKey)
        preferenceRevision &+= 1
    }

    func forgetProfile() {
        defaults.removeObject(forKey: Self.storageKey)
        preferenceRevision &+= 1
    }
}
