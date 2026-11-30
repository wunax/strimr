import Foundation
@testable import Strimr
import Testing

@MainActor
struct CurrentUserProfilePreferenceStoreTests {
    @Test func `profile is remembered only when tvOS allows it`() {
        let defaults = TestDefaults.make()
        var canRemember = false
        let store = CurrentUserProfilePreferenceStore(userDefaults: defaults) { canRemember }

        store.remember(profileID: "plex.marty")
        #expect(store.preferredProfileID == nil)
        #expect(defaults.string(forKey: CurrentUserProfilePreferenceStore.storageKey) == nil)

        canRemember = true
        store.remember(profileID: "plex.marty")
        #expect(store.preferredProfileID == "plex.marty")

        canRemember = false
        #expect(store.preferredProfileID == nil)
    }

    @Test func `forget removes the current Apple TV user's mapping`() {
        let defaults = TestDefaults.make()
        let store = CurrentUserProfilePreferenceStore(userDefaults: defaults) { true }
        store.remember(profileID: "plex.marty")

        store.forgetProfile()

        #expect(store.preferredProfileID == nil)
    }
}
