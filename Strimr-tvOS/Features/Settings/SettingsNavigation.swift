import SwiftUI

/// Keeps the settings navigation alive while Settings is open, so rebuilding the tab view
/// (switching the tab bar placement) does not send the user back to the first category.
@MainActor
final class SettingsNavigationCache {
    private var navigation: SettingsNavigation?
    private var profileID: String?

    /// The first category is known before the first frame, so neither the selection nor the detail page jumps.
    /// Another profile starts over, since its categories differ.
    func navigation(profileID: String?, canManageAccounts: Bool, isChildProfile: Bool) -> SettingsNavigation {
        let categories = SettingsCategory.visible(canManageAccounts: canManageAccounts, isChildProfile: isChildProfile)
        if let navigation, self.profileID == profileID, categories.contains(navigation.category) {
            return navigation
        }
        let navigation = SettingsNavigation(category: categories.first ?? .playback)
        self.navigation = navigation
        self.profileID = profileID
        return navigation
    }

    func reset() {
        navigation = nil
        profileID = nil
    }
}

/// Navigation stays inside the detail column; each category retains its own pages.
@MainActor
@Observable
final class SettingsNavigation {
    struct Page: Identifiable {
        let id = UUID()
        let title: LocalizedStringKey
        let content: AnyView
    }

    var category: SettingsCategory
    var pages: [SettingsCategory: [Page]] = [:]
    var sidebarFocused = true
    var sidebarRequest = 0
    var detailRequest = 0
    var pendingDetailFocus: String?
    var focusedControls: [String: String] = [:]
    var scrollOffsets: [String: CGFloat] = [:]
    /// A page loses its state when a picker page replaces it, and the picker's write must outlive that.
    @ObservationIgnored private var accountPreferencesViewModels: [String: AccountPreferencesViewModel] = [:]

    init(category: SettingsCategory) {
        self.category = category
    }

    func accountPreferencesViewModel(
        for target: AccountPreferencesTarget,
        generation: Int,
    ) -> AccountPreferencesViewModel {
        let key = "\(generation).\(target.id)"
        if let viewModel = accountPreferencesViewModels[key] {
            return viewModel
        }
        let viewModel = AccountPreferencesViewModel(service: target.service)
        accountPreferencesViewModels[key] = viewModel
        return viewModel
    }

    var currentPages: [Page] {
        pages[category, default: []]
    }

    var pageID: String {
        currentPages.last?.id.uuidString ?? category.rawValue
    }

    func push(_ title: LocalizedStringKey, @ViewBuilder content: () -> some View) {
        pages[category, default: []].append(Page(title: title, content: AnyView(content())))
        enterDetail()
    }

    func pop() {
        guard !currentPages.isEmpty else { return }
        if let page = pages[category]?.removeLast() {
            focusedControls[page.id.uuidString] = nil
            scrollOffsets[page.id.uuidString] = nil
        }
        enterDetail()
    }

    func finishSeerrSetup() {
        guard pages[.integrations, default: []].count > 1 else { return }
        pages[.integrations] = Array(pages[.integrations, default: []].prefix(1))
        if category == .integrations, !sidebarFocused {
            enterDetail()
        }
    }

    func restartSeerrSetup() {
        guard pages[.integrations, default: []].count > 2 else { return }
        pages[.integrations] = Array(pages[.integrations, default: []].prefix(2))
        if category == .integrations, !sidebarFocused {
            enterDetail()
        }
    }

    func enterDetail() {
        sidebarFocused = false
        pendingDetailFocus = pageID
        detailRequest += 1
    }

    /// Coming from the sidebar starts at the top of the page rather than the last focused control.
    func enterDetailFromSidebar() {
        focusedControls[pageID] = nil
        enterDetail()
    }

    func enterSidebar() {
        pendingDetailFocus = nil
        sidebarFocused = true
        sidebarRequest += 1
    }
}

enum SettingsCategory: String, CaseIterable, Identifiable {
    case parental, accounts, profiles, playback, player, audio, subtitles, appearance, homeNavigation
    case accountPreferences, integrations, privacy, about

    /// Restricted Plex profiles and child profiles cannot manage accounts nor profiles; only a child profile has its
    /// parental controls here.
    static func visible(canManageAccounts: Bool, isChildProfile: Bool = false) -> [SettingsCategory] {
        allCases.filter { category in
            switch category {
            case .parental: isChildProfile
            case .accounts, .profiles: canManageAccounts
            default: true
            }
        }
    }

    var id: String {
        rawValue
    }

    var title: LocalizedStringKey {
        switch self {
        case .parental: "parental.section.title"
        case .accounts: "settings.accounts.title"
        case .profiles: "profiles.title"
        case .playback: "settings.playback.title"
        case .player: "settings.player.title"
        case .audio: "settings.playback.audio.title"
        case .subtitles: "settings.playback.subtitles.title"
        case .accountPreferences: "settings.accountPreferences.title"
        case .appearance: "settings.appearance.title"
        case .homeNavigation: "settings.homeNavigation.title"
        case .integrations: "settings.integrations.title"
        case .privacy: "settings.privacy.title"
        case .about: "settings.about.title"
        }
    }

    var symbol: String {
        switch self {
        case .parental: "figure.and.child.holdinghands"
        case .accounts: "server.rack"
        case .profiles: "person.crop.circle"
        case .playback: "play.rectangle"
        case .player: "slider.horizontal.below.rectangle"
        case .audio: "speaker.wave.2"
        case .subtitles: "captions.bubble"
        case .accountPreferences: "person.text.rectangle"
        case .appearance: "paintbrush"
        case .homeNavigation: "rectangle.grid.2x2"
        case .integrations: "square.stack.3d.up"
        case .privacy: "hand.raised"
        case .about: "info.circle"
        }
    }
}

enum SettingsFocusTarget: Hashable {
    case category(SettingsCategory)
    case control(pageID: String, id: String)
    case back
    case detailEntry
    case sidebarEntry
}

struct SettingsFocusCandidate: Equatable {
    let pageID: String
    let id: String
    let isDefault: Bool

    var target: SettingsFocusTarget {
        .control(pageID: pageID, id: id)
    }
}

struct SettingsFocusCandidatesKey: PreferenceKey {
    static let defaultValue: [SettingsFocusCandidate] = []

    static func reduce(value: inout [SettingsFocusCandidate], nextValue: () -> [SettingsFocusCandidate]) {
        value.append(contentsOf: nextValue())
    }
}

private struct SettingsActualFocusKey: FocusedValueKey {
    typealias Value = SettingsFocusTarget
}

extension FocusedValues {
    var settingsActualFocus: SettingsFocusTarget? {
        get { self[SettingsActualFocusKey.self] }
        set { self[SettingsActualFocusKey.self] = newValue }
    }
}

struct SettingsScrollReadyKey: PreferenceKey {
    static let defaultValue: Set<String> = []

    static func reduce(value: inout Set<String>, nextValue: () -> Set<String>) {
        value.formUnion(nextValue())
    }
}

struct SettingsFocusContext {
    let pageID: String
    let active: Bool
}

extension EnvironmentValues {
    @Entry var settingsFocusContext: SettingsFocusContext?
    @Entry var settingsFocusBinding: FocusState<SettingsFocusTarget?>.Binding?
}

/// Only the current page participates in the focus tree.
struct SettingsDetailPage<Content: View>: View {
    let pageID: String
    @ViewBuilder let content: () -> Content

    var body: some View {
        content()
            .environment(\.settingsFocusContext, SettingsFocusContext(pageID: pageID, active: true))
    }
}

private struct SettingsControlFocus: ViewModifier {
    @Environment(SettingsNavigation.self) private var navigation
    @Environment(\.settingsFocusContext) private var context
    @Environment(\.settingsFocusBinding) private var focusBinding
    @Environment(\.isEnabled) private var isEnabled
    let id: String
    let isDefault: Bool
    let exitsLeft: Bool

    func body(content: Content) -> some View {
        if let context, let focusBinding {
            content
                .focused(focusBinding, equals: .control(pageID: context.pageID, id: id))
                .focusedValue(\.settingsActualFocus, .control(pageID: context.pageID, id: id))
                .preference(
                    key: SettingsFocusCandidatesKey.self,
                    value: context.active && isEnabled
                        ? [SettingsFocusCandidate(pageID: context.pageID, id: id, isDefault: isDefault)] : [],
                )
                .onMoveCommand { direction in
                    if direction == .left, exitsLeft {
                        navigation.enterSidebar()
                    }
                }
        } else {
            content
        }
    }
}

extension View {
    func settingsFocus(_ id: String, isDefault: Bool = false, exitsLeft: Bool = true) -> some View {
        modifier(SettingsControlFocus(id: id, isDefault: isDefault, exitsLeft: exitsLeft))
    }
}

struct SettingsLink<Label: View, Destination: View>: View {
    @Environment(SettingsNavigation.self) private var navigation
    let title: LocalizedStringKey
    @ViewBuilder let destination: () -> Destination
    @ViewBuilder let label: () -> Label

    var body: some View {
        Button {
            navigation.push(title, content: destination)
        } label: {
            label()
        }
    }
}

extension SettingsLink where Label == Text {
    init(_ title: LocalizedStringKey, @ViewBuilder destination: @escaping () -> Destination) {
        self.title = title
        self.destination = destination
        label = { Text(title) }
    }
}

struct SettingsPicker<Value: Hashable>: View {
    @Environment(SettingsNavigation.self) private var navigation
    let title: LocalizedStringKey
    let description: LocalizedStringKey?
    @Binding var selection: Value
    let options: [Value]
    let optionTitle: (Value) -> Text

    init(
        _ title: LocalizedStringKey,
        description: LocalizedStringKey? = nil,
        selection: Binding<Value>,
        options: [Value],
        optionTitle: @escaping (Value) -> Text,
    ) {
        self.title = title
        self.description = description
        _selection = selection
        self.options = options
        self.optionTitle = optionTitle
    }

    var body: some View {
        Button {
            navigation.push(title) {
                SettingsOptionsView(selection: $selection, options: options, optionTitle: optionTitle)
            }
        } label: {
            HStack(alignment: .firstTextBaseline, spacing: 20) {
                SettingsRowLabel(title, description: description)
                Spacer(minLength: 16)
                optionTitle(selection)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.trailing)
                Image(systemName: "chevron.right")
                    .font(.cardMetadata.weight(.semibold))
                    .foregroundStyle(.secondary)
            }
        }
    }
}

private struct SettingsOptionsView<Value: Hashable>: View {
    @Environment(SettingsNavigation.self) private var navigation
    @Binding var selection: Value
    let options: [Value]
    let optionTitle: (Value) -> Text

    var body: some View {
        SettingsList {
            ForEach(Array(options.enumerated()), id: \.element) { index, value in
                Button {
                    selection = value
                    navigation.pop()
                } label: {
                    HStack {
                        optionTitle(value)
                        Spacer()
                        if selection == value {
                            Image(systemName: "checkmark")
                                .foregroundStyle(Color.selectionAccent)
                        }
                    }
                }
                .id(value)
                .settingsFocus("option-\(index)", isDefault: selection == value)
                .accessibilityAddTraits(selection == value ? .isSelected : [])
            }
        }
    }
}
