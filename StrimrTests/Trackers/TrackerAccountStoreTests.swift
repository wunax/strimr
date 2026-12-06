import Foundation
@testable import Strimr
import Testing

@MainActor
struct TrackerAccountStoreTests {
    private let defaults = TestDefaults.make()

    @Test func `settings saved before ratings existed still load, sending ratings`() {
        let saved = #"{"username":"alice","isEnabled":false,"excludedLibraries":["lib"],"needsReconnect":true}"#
        defaults.set(Data(saved.utf8), forKey: "strimr.trackers.settings.trakt.p1")
        let store = TrackerAccountStore(userDefaults: defaults, secureStore: InMemorySecureStore())

        let settings = store.settings(.trakt, profileID: "p1")

        #expect(settings == TrackerAccountSettings(
            username: "alice",
            isEnabled: false,
            excludedLibraries: ["lib"],
            needsReconnect: true,
            sendsRatings: true,
        ))
    }

    @Test func `sending ratings is saved`() {
        let store = TrackerAccountStore(userDefaults: defaults, secureStore: InMemorySecureStore())
        var settings = TrackerAccountSettings()
        settings.sendsRatings = false

        store.saveSettings(settings, service: .simkl, profileID: "p1")

        #expect(store.settings(.simkl, profileID: "p1").sendsRatings == false)
    }
}
