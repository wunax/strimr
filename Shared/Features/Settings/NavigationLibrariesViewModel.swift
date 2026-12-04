import Observation
import SwiftUI

/// Libraries pinned in the tab bar or the sidebar, per profile.
@MainActor
@Observable
final class NavigationLibrariesViewModel {
    private let settingsManager: SettingsManager
    private let libraryStore: LibraryStore

    private var navigationLibraries: [LibraryIdentity] {
        settingsManager.libraryPreferences(profileID: libraryStore.profileID).navigationLibraries
    }

    var libraries: [Library] {
        let allLibraries = libraryStore.libraries
        let selected = navigationLibraries
        let byIdentity = Dictionary(allLibraries.map { ($0.identity, $0) }, uniquingKeysWith: { first, _ in first })
        let selectedSet = Set(selected)
        return selected.compactMap { byIdentity[$0] } + allLibraries.filter { !selectedSet.contains($0.identity) }
    }

    var isLoading: Bool {
        libraryStore.isLoading
    }

    var loadFailed: Bool {
        libraryStore.loadFailed
    }

    init(settingsManager: SettingsManager, libraryStore: LibraryStore) {
        self.settingsManager = settingsManager
        self.libraryStore = libraryStore
    }

    func loadLibraries() async {
        try? await libraryStore.loadLibraries()
    }

    func subtitle(for library: Library) -> String? {
        libraryStore.showsServerNames ? libraryStore.serverName(for: library) : nil
    }

    func navigationBinding(for library: Library) -> Binding<Bool> {
        Binding(
            get: { self.isSelected(library) },
            set: { pinned in
                self.settingsManager.updateLibraryPreferences(profileID: self.libraryStore.profileID) {
                    $0.setPinned(library.identity, pinned: pinned)
                }
            },
        )
    }

    func isSelected(_ library: Library) -> Bool {
        navigationLibraries.contains(library.identity)
    }

    var selectedCount: Int {
        libraries.count(where: isSelected)
    }

    var displayedSelectedLibraries: [Library] {
        let visible = Dictionary(
            uniqueKeysWithValues: libraryStore.visibleLibraries.map { ($0.identity, $0) },
        )
        return navigationLibraries.compactMap { visible[$0] }
    }

    var displayedUnselectedLibraries: [Library] {
        libraryStore.visibleLibraries.filter { !isSelected($0) }
    }

    /// Moves a pinned library; pinned libraries of servers missing from the list keep their place at the end.
    func moveLibrary(at index: Int, by offset: Int) {
        var visible = displayedSelectedLibraries.map(\.identity)
        let destination = index + offset
        guard visible.indices.contains(index), visible.indices.contains(destination) else { return }
        visible.insert(visible.remove(at: index), at: destination)
        let absent = navigationLibraries.filter { !visible.contains($0) }
        update(visible + absent)
    }

    func moveLibraries(fromOffsets offsets: IndexSet, toOffset destination: Int) {
        var visible = displayedSelectedLibraries.map(\.identity)
        visible.move(fromOffsets: offsets, toOffset: destination)
        let absent = navigationLibraries.filter { !visible.contains($0) }
        update(visible + absent)
    }

    private func update(_ libraries: [LibraryIdentity]) {
        settingsManager.updateLibraryPreferences(profileID: libraryStore.profileID) {
            $0.navigationLibraries = libraries
        }
    }
}
