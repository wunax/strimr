import Foundation
@testable import Strimr
import Testing

struct ParentalControlsTests {
    private let server = ServerIdentity(provider: .plex, id: "server")

    @Test func `a profile saved before parental controls decodes as a regular profile`() throws {
        let json = #"{"id":"local.anna","name":"Anna"}"#
        let profile = try JSONDecoder().decode(LocalProfile.self, from: Data(json.utf8))

        #expect(profile.parentalControls == nil)
        #expect(!StrimrProfile.local(profile).isChild)
        #expect(!StrimrProfile.local(profile).isRestricted)
    }

    @Test func `parental controls survive a round trip`() throws {
        let controls = ParentalControls(
            libraries: .only([LibraryIdentity(server: server, libraryID: "4")]),
            maxAge: 7,
            allowsUnrated: true,
            allowsLiveTV: true,
        )
        let profile = LocalProfile(id: "local.kids", name: "Kids", parentalControls: controls)

        let decoded = try JSONDecoder().decode(LocalProfile.self, from: JSONEncoder().encode(profile))

        #expect(decoded.parentalControls == controls)
    }

    @Test func `missing fields take safe defaults`() throws {
        let controls = try JSONDecoder().decode(ParentalControls.self, from: Data(#"{"maxAge":12}"#.utf8))

        #expect(controls == ParentalControls(libraries: .all, maxAge: 12, allowsUnrated: false, allowsLiveTV: false))
    }

    @Test func `a child profile is restricted`() {
        let profile = StrimrProfile.local(LocalProfile(name: "Kids", parentalControls: ParentalControls()))

        #expect(profile.isChild)
        #expect(profile.isRestricted)
    }

    @Test func `all libraries without an age limit restricts nothing`() {
        #expect(!ParentalControls(libraries: .all, maxAge: nil).restrictsContent)
        #expect(ParentalControls(libraries: .all, maxAge: 12).restrictsContent)
        #expect(ParentalControls(libraries: .only([]), maxAge: nil).restrictsContent)
    }

    @Test func `allowed libraries are listed per server`() {
        let other = ServerIdentity(provider: .plex, id: "other")
        let controls = ParentalControls(libraries: .only([
            LibraryIdentity(server: server, libraryID: "1"),
            LibraryIdentity(server: other, libraryID: "2"),
        ]))

        #expect(controls.allowedLibraryIDs(on: server) == ["1"])
        #expect(ParentalControls().allowedLibraryIDs(on: server) == nil)
    }
}
