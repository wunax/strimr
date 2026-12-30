import SwiftUI

/// What the server knows about a title: when it was played, by whom, and which parts of it the most.
struct PlexTitleInspector: View {
    let model: PlexDashboardViewModel
    let media: PlexDashboardPlay
    let summary: PlexDashboardPlaySummary
    let bars: [PlexDashboardBucket]
    /// The selected entry of the history. Its figures cover only the loaded plays.
    var run: PlexDashboardRun?
    let openKey: String?
    let onOpen: (String) -> Void

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                PlexInspectorHeader(
                    media: media,
                    subtitle: media.kind.titleLabel,
                    repository: model.repository,
                    onOpen: openKey.map { key in { onOpen(key) } },
                )
                if let run {
                    PlexInspectorRun(run: run, userName: model.userName(run.latest.accountID))
                }
                PlexInspectorSection(
                    title: playsTitle,
                    detail: String(localized: "plex.dashboard.plays \(summary.plays)"),
                ) {
                    PlexDashboardPlaysChart(bars: bars, color: media.kind.color).frame(height: 112)
                }
                if !summary.users.isEmpty {
                    PlexInspectorUsers(model: model, users: summary.users, color: media.kind.color)
                }
                if run == nil {
                    PlexInspectorRecentPlays(model: model, plays: summary.recent)
                }
                if summary.items.count > 1, media.kind == .episode || media.kind == .track {
                    PlexInspectorSection(
                        title: media.kind == .track
                            ? String(localized: "plex.dashboard.mostPlayedTracks")
                            : String(localized: "plex.dashboard.mostPlayedEpisodes"),
                    ) {
                        ForEach(summary.items.prefix(5)) { item in
                            HStack {
                                Text(item.label).lineLimit(1).help(item.label)
                                Spacer()
                                Text(item.count, format: .number).monospacedDigit().foregroundStyle(Color.plexQuiet)
                            }
                            .accessibilityElement(children: .combine)
                        }
                    }
                }
                if run != nil {
                    note("plex.dashboard.loadedOnly")
                } else if model.rankingsIncomplete {
                    note("plex.dashboard.rankingsLimited")
                }
            }
            .padding(16)
        }
    }

    private var playsTitle: String {
        guard let first = bars.first?.start, let last = bars.last?.end else {
            return PlexDashboardBucket.Unit.day.playsTitle
        }
        let days = Calendar.current.dateComponents([.day], from: first, to: last).day ?? 0
        return PlexDashboardBucket.Unit(days: days).playsTitle
    }

    private func note(_ text: LocalizedStringKey) -> some View {
        Text(text).font(.subheadline).foregroundStyle(Color.plexQuiet)
    }
}

/// The panel for an entry of the history: its own plays, then the plays of its title in the loaded history.
struct PlexHistoryInspector: View {
    let model: PlexDashboardViewModel
    let run: PlexDashboardRun
    let onOpen: (String) -> Void

    var body: some View {
        let summary = model.historySummary.title(run.latest.titleID)
        PlexTitleInspector(
            model: model,
            media: run.latest,
            summary: summary,
            bars: bars(of: summary),
            run: run,
            openKey: run.detailKey,
            onOpen: onOpen,
        )
    }

    /// The same span as the chart of the page, in bars that fit the panel.
    private func bars(of summary: PlexDashboardPlaySummary) -> [PlexDashboardBucket] {
        guard let first = model.historySummary.bars.first?.start,
              let last = model.historySummary.bars.last?.end else { return [] }
        let days = Calendar.current.dateComponents([.day], from: first, to: last).day ?? 0
        let scale = PlexDashboardBucket.scale(
            from: first,
            through: last.addingTimeInterval(-1),
            unit: .init(days: days),
        )
        return PlexDashboardBucket.buckets(of: summary.playsPerDay, on: scale)
    }
}

private struct PlexInspectorRun: View {
    let run: PlexDashboardRun
    let userName: String

    var body: some View {
        PlexInspectorSection(title: day, detail: userName) {
            ForEach(run.plays.reversed()) { play in
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(play.viewedAt?.formatted(date: .omitted, time: .shortened) ?? "")
                        .monospacedDigit()
                        .foregroundStyle(Color.plexQuiet)
                    Text(play.subtitle ?? play.title).lineLimit(2)
                }
                .accessibilityElement(children: .combine)
            }
        }
    }

    private var day: String {
        guard let date = run.latest.viewedAt else { return String(localized: "plex.dashboard.unknownDate") }
        return PlexDashboardDates.relative(date, otherwise: .dateTime.weekday(.wide).day().month(.abbreviated))
    }
}

private struct PlexInspectorUsers: View {
    let model: PlexDashboardViewModel
    let users: [PlexDashboardCount]
    let color: Color

    var body: some View {
        let most = CGFloat(users.first?.count ?? 1)
        PlexInspectorSection(title: String(localized: "plex.dashboard.column.users")) {
            Grid(alignment: .leading, horizontalSpacing: 8, verticalSpacing: 8) {
                ForEach(users) { user in
                    GridRow {
                        PlexDashboardAvatar(url: model.userAvatar(user.id), size: 20)
                        Text(model.userName(user.id)).lineLimit(1)
                        GeometryReader { geometry in
                            Capsule().fill(color)
                                .frame(width: max(6, geometry.size.width * CGFloat(user.count) / most), height: 6)
                                .frame(maxHeight: .infinity)
                        }
                        .frame(minWidth: 40)
                        .frame(height: 20)
                        .accessibilityHidden(true)
                        Text(user.count, format: .number)
                            .monospacedDigit()
                            .gridColumnAlignment(.trailing)
                            .accessibilityLabel(Text("plex.dashboard.plays \(user.count)"))
                    }
                }
            }
        }
    }
}

private struct PlexInspectorRecentPlays: View {
    let model: PlexDashboardViewModel
    let plays: [PlexDashboardPlay]

    var body: some View {
        PlexInspectorSection(title: String(localized: "plex.dashboard.lastPlays")) {
            ForEach(plays) { play in
                HStack(spacing: 8) {
                    PlexDashboardAvatar(url: model.userAvatar(play.accountID), size: 20)
                    Text(model.userName(play.accountID)).lineLimit(1)
                    Spacer()
                    if let date = play.viewedAt {
                        Text(date, format: .dateTime.day().month(.abbreviated).hour().minute())
                            .monospacedDigit()
                            .foregroundStyle(Color.plexQuiet)
                    }
                }
                .accessibilityElement(children: .combine)
            }
        }
    }
}
