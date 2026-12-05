import SwiftUI

@MainActor
struct LibrariesSettingsView: View {
    let settingsManager: SettingsManager
    let libraryStore: LibraryStore

    @State private var displayedViewModel: DisplayedLibrariesViewModel
    @State private var navigationViewModel: NavigationLibrariesViewModel

    init(settingsManager: SettingsManager, libraryStore: LibraryStore) {
        self.settingsManager = settingsManager
        self.libraryStore = libraryStore
        _displayedViewModel = State(initialValue: DisplayedLibrariesViewModel(
            settingsManager: settingsManager,
            libraryStore: libraryStore,
        ))
        _navigationViewModel = State(initialValue: NavigationLibrariesViewModel(
            settingsManager: settingsManager,
            libraryStore: libraryStore,
        ))
    }

    var body: some View {
        #if os(tvOS)
            SettingsList { sections }
        #else
            List { sections }
                .insetListStyle()
                .navigationTitle("settings.interface.manageLibraries")
        #endif
    }

    @ViewBuilder
    private var sections: some View {
        Section {
            if libraryStore.isLoading, displayedViewModel.libraries.isEmpty {
                ProgressView()
            } else if displayedViewModel.libraries.isEmpty {
                Text("settings.interface.displayedLibraries.empty")
                    .foregroundStyle(.secondary)
            } else {
                generalLibraryRows
            }
        } header: {
            Text("settings.interface.libraries.configuration")
        } footer: {
            Text("settings.interface.libraries.configuration.footer")
        }
        .task {
            await displayedViewModel.loadLibraries()
        }

        Section {
            sidebarRows
        } header: {
            Text("settings.interface.libraries.sidebarOrder")
        } footer: {
            Text("settings.interface.libraries.sidebarOrder.footer")
        }
    }

    private var generalLibraryRows: some View {
        #if os(tvOS)
            ForEach(Array(displayedViewModel.libraries.enumerated()), id: \.element.identity) { index, library in
                generalLibraryRow(library, at: index)
            }
        #else
            ForEach(Array(displayedViewModel.libraries.enumerated()), id: \.element.identity) { index, library in
                generalLibraryRow(library, at: index)
            }
            .onMove(perform: displayedViewModel.moveLibraries)
        #endif
    }

    @ViewBuilder
    private var sidebarRows: some View {
        sidebarSelectedRows
        ForEach(navigationViewModel.displayedUnselectedLibraries, id: \.identity) { library in
            sidebarRow(library)
        }
    }

    private var sidebarSelectedRows: some View {
        #if os(tvOS)
            ForEach(
                Array(navigationViewModel.displayedSelectedLibraries.enumerated()),
                id: \.element.identity,
            ) { index, library in
                sidebarRow(library, selectedIndex: index)
            }
        #else
            ForEach(
                Array(navigationViewModel.displayedSelectedLibraries.enumerated()),
                id: \.element.identity,
            ) { index, library in
                sidebarRow(library, selectedIndex: index)
            }
            .onMove(perform: navigationViewModel.moveLibraries)
        #endif
    }

    @ViewBuilder
    private func generalLibraryRow(_ library: Library, at index: Int) -> some View {
        if library.type == .movie {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 14) {
                    displayedToggle(for: library)
                    movieCardStylePicker(for: library)
                    movieContentNamePicker(for: library)
                    generalOrderButtons(for: index)
                }

                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 14) {
                        displayedToggle(for: library)
                        generalOrderButtons(for: index)
                    }

                    HStack(spacing: 14) {
                        movieCardStylePicker(for: library)
                        movieContentNamePicker(for: library)
                    }
                }
            }
        } else {
            HStack(spacing: 14) {
                displayedToggle(for: library)
                generalOrderButtons(for: index)
            }
        }
    }

    private func displayedToggle(for library: Library) -> some View {
        Toggle(isOn: displayedBinding(for: library)) {
            LibrarySettingsLabel(
                title: library.title,
                subtitle: displayedViewModel.subtitle(for: library),
            )
            .padding(.leading, 18)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func movieCardStylePicker(for library: Library) -> some View {
        Picker(
            "settings.interface.libraries.cards.title",
            selection: Binding(
                get: { settingsManager.movieCardStyle(for: library) },
                set: { settingsManager.setMovieCardStyle($0, for: library) },
            ),
        ) {
            ForEach(MovieLibraryCardStyle.allCases, id: \.self) { style in
                Text(style.title).tag(style)
            }
        }
        .labelsHidden()
        .frame(width: 150)
        .accessibilityLabel(Text("settings.interface.libraries.cards.title"))
    }

    private func movieContentNamePicker(for library: Library) -> some View {
        Picker(
            "settings.interface.libraries.contentName.title",
            selection: Binding(
                get: { settingsManager.movieContentName(for: library) },
                set: { settingsManager.setMovieContentName($0, for: library) },
            ),
        ) {
            ForEach(MovieLibraryContentName.allCases, id: \.self) { name in
                Text(name.title).tag(name)
            }
        }
        .labelsHidden()
        .frame(width: 130)
        .accessibilityLabel(Text("settings.interface.libraries.contentName.title"))
    }

    private func generalOrderButtons(for index: Int) -> some View {
        orderButtons(
            canMoveUp: index > 0,
            canMoveDown: index < displayedViewModel.libraries.count - 1,
        ) { offset in
            displayedViewModel.moveLibrary(at: index, by: offset)
        }
    }

    private func sidebarRow(_ library: Library, selectedIndex: Int? = nil) -> some View {
        HStack {
            Toggle(isOn: sidebarBinding(for: library)) {
                LibrarySettingsLabel(
                    title: library.title,
                    subtitle: navigationViewModel.subtitle(for: library),
                )
                .padding(.leading, 18)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            if let selectedIndex {
                orderButtons(
                    canMoveUp: selectedIndex > 0,
                    canMoveDown: selectedIndex < navigationViewModel.displayedSelectedLibraries.count - 1,
                ) { offset in
                    navigationViewModel.moveLibrary(at: selectedIndex, by: offset)
                }
            }
        }
    }

    private func orderButtons(
        canMoveUp: Bool,
        canMoveDown: Bool,
        move: @escaping (Int) -> Void,
    ) -> some View {
        HStack(spacing: 8) {
            reorderButton(
                systemImage: "arrow.up",
                label: "settings.interface.homeRows.moveUp",
                disabled: !canMoveUp,
            ) { move(-1) }
            reorderButton(
                systemImage: "arrow.down",
                label: "settings.interface.homeRows.moveDown",
                disabled: !canMoveDown,
            ) { move(1) }
        }
    }

    private func reorderButton(
        systemImage: String,
        label: LocalizedStringKey,
        disabled: Bool,
        action: @escaping () -> Void,
    ) -> some View {
        Button(action: action) {
            Image(systemName: systemImage)
        }
        #if os(tvOS)
        .buttonStyle(.bordered)
        #else
        .buttonStyle(.borderless)
        #endif
        .foregroundStyle(.secondary)
        .accessibilityLabel(Text(label))
        .disabled(disabled)
    }

    private func displayedBinding(for library: Library) -> Binding<Bool> {
        let binding = displayedViewModel.displayedBinding(for: library)
        return Binding(
            get: { binding.wrappedValue },
            set: { displayed in
                binding.wrappedValue = displayed
                if !displayed {
                    navigationViewModel.navigationBinding(for: library).wrappedValue = false
                }
            },
        )
    }

    private func sidebarBinding(for library: Library) -> Binding<Bool> {
        navigationViewModel.navigationBinding(for: library)
    }
}
