import SwiftUI

/// The dashboard on macOS: one page per tab, and a panel on the right with the details of the selected entry.
struct PlexServerPages: View {
    @Bindable var model: PlexDashboardViewModel
    let onOpen: (String) -> Void
    let onStop: (PlexDashboardPlay) -> Void
    @State private var titleID: String?
    @State private var runID: String?
    @State private var streamID: String?
    @State private var showsDetails = true
    @State private var pageSize = PlexDashboardPageSize.regular

    var body: some View {
        Group {
            switch model.tab {
            case .dashboard: PlexDashboardPage(model: model, streamID: $streamID)
            case .history: PlexHistoryPage(model: model, selection: $runID, onOpen: onOpen)
            case .topPlayed: PlexTopPlayedPage(model: model, selection: $titleID, onOpen: onOpen)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .environment(\.plexDashboardPageSize, pageSize)
        .onGeometryChange(for: PlexDashboardPageSize.self) { .init(width: $0.size.width) } action: { pageSize = $0 }
        .inspector(isPresented: isPanelPresented) {
            panel
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                .inspectorColumnWidth(min: 260, ideal: 300, max: 380)
        }
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button {
                    isPanelPresented.wrappedValue.toggle()
                } label: {
                    Image(systemName: "sidebar.right")
                }
                .help("plex.dashboard.toggleDetails")
                .accessibilityLabel("plex.dashboard.toggleDetails")
                .disabled(model.tab == .dashboard && streamID == nil && model.sessions.isEmpty)
            }
        }
        // A finished stream closes the panel. A failed request says nothing about the stream, so it stays selected.
        .onChange(of: model.sessions.map(\.streamID)) { _, streams in
            if let streamID, !streams.contains(streamID) {
                self.streamID = nil
            }
        }
    }

    /// The panel accompanies the lists all the time, but opens on the dashboard only for a selected stream.
    private var isPanelPresented: Binding<Bool> {
        Binding {
            model.tab == .dashboard ? streamID != nil : showsDetails
        } set: { isPresented in
            if model.tab == .dashboard {
                streamID = isPresented ? streamID ?? model.sessions.first?.streamID : nil
            } else {
                showsDetails = isPresented
            }
        }
    }

    @ViewBuilder private var panel: some View {
        switch model.tab {
        case .dashboard:
            if let error = model.errors[.sessions] {
                ContentUnavailableView(error, systemImage: "wifi.exclamationmark")
            } else if let stream = model.sessions.first(where: { $0.streamID == streamID }) {
                PlexStreamInspector(model: model, stream: stream, onOpen: onOpen, onStop: onStop)
            }
        case .history:
            if let run = model.run(selected: runID) {
                PlexHistoryInspector(model: model, run: run, onOpen: onOpen).id(run.id)
            }
        case .topPlayed:
            if let title = model.topTitle(selected: titleID) {
                PlexTitleInspector(
                    model: model,
                    media: title.media,
                    summary: title.summary,
                    bars: title.bars,
                    openKey: title.openKey,
                    onOpen: onOpen,
                ).id(title.id)
            }
        }
    }
}

extension PlexDashboardViewModel {
    /// The selected title, or the first one while the selected title is not in the list, such as during a refresh.
    func topTitle(selected id: String?) -> PlexDashboardTopTitle? {
        guard errors[.rankings] == nil else { return nil }
        let titles = filteredTopTitles
        return titles.first { $0.id == id } ?? titles.first
    }

    /// The selected entry of the history, or the first one while the selected entry is not in the list.
    func run(selected id: String?) -> PlexDashboardRun? {
        for day in historySummary.days {
            if let run = day.runs.first(where: { $0.id == id }) {
                return run
            }
        }
        return historySummary.days.first?.runs.first
    }
}

extension PlexDashboardTopTitle {
    /// The page of the movie or show, if the app has one.
    var openKey: String? {
        media.canOpenDetail && !media.groupKey.isEmpty ? media.groupKey : nil
    }
}
