import SwiftUI

/// The loaded plays: a chart to jump to a day, and below it the days with what was watched, newest first.
struct PlexHistoryPage: View {
    @Bindable var model: PlexDashboardViewModel
    @Binding var selection: String?
    let onOpen: (String) -> Void

    private var users: [PlexDashboardUser] {
        model.selectableUsers.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    var body: some View {
        ScrollViewReader { reader in
            VStack(spacing: 0) {
                PlexDashboardHeader(note: hasFilterError ? "plex.dashboard.filtersUnavailable" : nil) {
                    PlexDashboardPeriodHeading(period: $model.historyPeriod, includesAll: true, detail: loadedPlays)
                } filters: {
                    Picker("plex.dashboard.user", selection: $model.userID) {
                        Text("plex.dashboard.allUsers").tag("")
                        ForEach(users) { Text($0.name).tag($0.id) }
                        // The active filter keeps its option even if the account drops out of the list.
                        if !model.userID.isEmpty, !users.contains(where: { $0.id == model.userID }) {
                            Text(model.userName(model.userID)).tag(model.userID)
                        }
                    }
                    Picker("plex.dashboard.library", selection: $model.libraryID) {
                        Text("plex.dashboard.allLibraries").tag("")
                        ForEach(model.libraries) { Text($0.name).tag($0.id) }
                    }
                }
                if model.history.isEmpty {
                    status.frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    let current = model.run(selected: selection)
                    if model.historySummary.bars.count > 1 {
                        PlexDashboardPlaysChart(
                            bars: model.historySummary.bars,
                            color: Color(nsColor: .systemGray),
                            highlighted: current?.latest.viewedAt,
                            isFirstBarPartial: model.historyHasMore,
                        ) { bar in
                            jump(to: bar, reader: reader)
                        }
                        .frame(height: 112)
                        .padding(.horizontal, 24)
                        .padding(.bottom, 14)
                    }
                    Divider().padding(.horizontal, 24)
                    days(current: current, reader: reader)
                }
            }
            .frame(maxWidth: 1180)
            .frame(maxWidth: .infinity)
        }
    }

    private func days(current: PlexDashboardRun?, reader: ScrollViewProxy) -> some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                ForEach(model.historySummary.days) { day in
                    PlexHistoryDayView(
                        model: model,
                        day: day,
                        // Older plays of the last loaded day may still be on the server.
                        isPartial: model.historyHasMore && day.id == model.historySummary.days.last?.id,
                        selection: current?.id,
                        select: { selection = $0 },
                        onOpen: onOpen,
                    )
                    Divider().padding(.horizontal, 24)
                }
                footer
            }
            .padding(.bottom, 24)
        }
        .plexDashboardKeyboard(
            ids: { model.historySummary.days.flatMap { $0.runs.map(\.id) } },
            current: current?.id,
        ) { id in
            selection = id
            reader.scrollTo(id)
        } open: {
            if let key = current?.detailKey {
                onOpen(key)
            }
        } jump: { step in
            let days = model.historySummary.days
            guard let index = days.firstIndex(where: { $0.runs.contains { $0.id == current?.id } }),
                  days.indices.contains(index + step) else { return }
            show(days[index + step], reader: reader)
        }
    }

    /// Opens the newest day of the bar.
    private func jump(to bar: PlexDashboardBucket, reader: ScrollViewProxy) {
        guard let day = model.historySummary.days.first(where: { day in
            day.date.map { $0 >= bar.start && $0 < bar.end } == true
        }) else { return }
        show(day, reader: reader)
    }

    private func show(_ day: PlexDashboardHistoryDay, reader: ScrollViewProxy) {
        selection = day.runs.first?.id
        reader.scrollTo(day.id, anchor: .top)
    }

    private var hasFilterError: Bool {
        model.errors[.users] != nil || model.errors[.libraries] != nil
    }

    private var loadedPlays: String {
        guard !model.history.isEmpty else { return "" }
        let plays = String(localized: "plex.dashboard.plays \(model.history.count)")
        guard let first = model.historySummary.bars.first?.start else { return plays }
        return String(localized: "plex.dashboard.since \(plays) \(PlexDashboardDates.day(first, month: .wide))")
    }

    @ViewBuilder private var status: some View {
        if let error = model.errors[.history] {
            ContentUnavailableView {
                Label(error, systemImage: "exclamationmark.circle")
            } actions: {
                Button("common.actions.retry") { Task { await model.loadHistory(reset: true) } }
            }
        } else if model.loading.contains(.history) {
            ProgressView()
        } else {
            ContentUnavailableView {
                Label("plex.dashboard.noHistory", systemImage: "clock")
            } actions: {
                // A page can hold no usable rows while later pages still do.
                if model.historyHasMore {
                    loadMore
                }
            }
        }
    }

    private var loadMore: some View {
        Button("plex.dashboard.loadMore") { Task { await model.loadHistory(reset: false) } }
    }

    /// Paging stays an explicit action, as on iOS, so scrolling never starts a request on its own.
    private var footer: some View {
        HStack(spacing: 12) {
            if let error = model.errors[.history] {
                Text(error).foregroundStyle(Color.plexQuiet)
                Button("common.actions.retry") { Task { await model.loadHistory(reset: false) } }
            } else if model.loading.contains(.history) {
                ProgressView().controlSize(.small)
            } else if model.historyHasMore {
                loadMore
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 18)
    }
}

private struct PlexHistoryDayView: View {
    @Environment(\.plexDashboardPageSize) private var pageSize
    let model: PlexDashboardViewModel
    let day: PlexDashboardHistoryDay
    let isPartial: Bool
    let selection: String?
    let select: (String) -> Void
    let onOpen: (String) -> Void

    var body: some View {
        let layout = pageSize == .regular
            ? AnyLayout(HStackLayout(alignment: .top, spacing: 0))
            : AnyLayout(VStackLayout(alignment: .leading, spacing: 0))
        layout {
            PlexHistoryDayLabel(day: day, isPartial: isPartial, showsHours: pageSize == .regular)
                .frame(width: pageSize == .regular ? 176 : nil, alignment: .leading)
                .padding(.leading, 24)
                .padding(.top, 14)
            VStack(spacing: 0) {
                ForEach(day.runs) { run in
                    PlexHistoryRow(model: model, run: run)
                        .plexDashboardEntry(
                            isSelected: run.id == selection,
                            select: { select(run.id) },
                            open: run.detailKey.map { key in { onOpen(key) } },
                        )
                        .id(run.id)
                }
            }
            .padding(.vertical, 6)
            .padding(.leading, pageSize == .regular ? 0 : 16)
            .padding(.trailing, 16)
        }
    }
}

/// The day in the margin, with a line from midnight to midnight that shows when something was watched.
private struct PlexHistoryDayLabel: View {
    let day: PlexDashboardHistoryDay
    let isPartial: Bool
    let showsHours: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.title3.weight(.semibold))
            Text(detail).font(.callout).foregroundStyle(Color.plexQuiet)
            if showsHours, day.date != nil {
                PlexHistoryHours(plays: day.plays).frame(width: 140, height: 36).padding(.top, 8)
            }
        }
        .padding(.bottom, showsHours ? 14 : 2)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }

    private var title: String {
        guard let date = day.date else { return String(localized: "plex.dashboard.unknownDate") }
        return PlexDashboardDates.relative(date, otherwise: .dateTime.weekday(.wide))
    }

    private var detail: String {
        [
            day.date.map { PlexDashboardDates.day($0) },
            isPartial ? nil : String(localized: "plex.dashboard.plays \(day.plays.count)"),
        ].compactMap(\.self).joined(separator: " · ")
    }
}

private struct PlexHistoryHours: View {
    let plays: [PlexDashboardPlay]
    private let hours = [0, 6, 12, 18, 24]

    var body: some View {
        Canvas { context, size in
            let line: CGFloat = 19
            context.fill(Path(CGRect(x: 0, y: line - 1, width: size.width, height: 1)), with: .style(.quaternary))
            for hour in hours {
                let x = size.width * CGFloat(hour) / 24
                context.fill(
                    Path(CGRect(x: min(size.width - 1, x), y: line - 4, width: 1, height: 4)),
                    with: .style(.tertiary),
                )
                context.draw(
                    Text(hour, format: .number).font(.caption).monospacedDigit().foregroundStyle(Color.plexQuiet),
                    at: CGPoint(x: x, y: line + 10),
                    anchor: hour == 0 ? .leading : hour == 24 ? .trailing : .center,
                )
            }
            for play in plays {
                guard let date = play.viewedAt else { continue }
                // The time on the clock, so the marks match the hours on days with 23 or 25 hours too.
                let time = Calendar.current.dateComponents([.hour, .minute], from: date)
                let minutes = CGFloat((time.hour ?? 0) * 60 + (time.minute ?? 0))
                let mark = CGRect(x: size.width * minutes / 1440 - 1.5, y: 0, width: 3, height: line - 5)
                context.fill(Path(roundedRect: mark, cornerRadius: 1.5), with: .color(play.kind.color))
            }
        }
        .accessibilityHidden(true)
    }
}

private struct PlexHistoryRow: View {
    @Environment(\.plexDashboardPageSize) private var pageSize
    let model: PlexDashboardViewModel
    let run: PlexDashboardRun

    var body: some View {
        let play = run.latest
        HStack(spacing: 12) {
            Text(play.viewedAt?.formatted(date: .omitted, time: .shortened) ?? "")
                .monospacedDigit()
                .foregroundStyle(Color.plexQuiet)
                .frame(width: 62, alignment: .trailing)
            PlexDashboardPoster(path: play.thumb, repository: model.repository, width: 28)
            VStack(alignment: .leading, spacing: 2) {
                Text(play.title).fontWeight(.medium)
                Text(run.subtitle ?? " ").font(.callout).foregroundStyle(Color.plexQuiet)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if pageSize != .narrow {
                HStack(spacing: 5) {
                    Image(systemName: play.kind.symbol)
                        .foregroundStyle(play.kind.color)
                        .frame(width: 18)
                        .accessibilityHidden(true)
                    Text(play.kind.itemCount(run.plays.count) ?? play.kind.titleLabel)
                        .foregroundStyle(Color.plexQuiet)
                }
                .font(.callout)
                .frame(width: 112, alignment: .leading)
            }
            HStack(spacing: 8) {
                PlexDashboardAvatar(url: model.userAvatar(play.accountID), size: 22)
                Text(model.userName(play.accountID))
            }
            .frame(width: pageSize == .narrow ? 96 : 128, alignment: .leading)
        }
        .lineLimit(1)
        .padding(.horizontal, 8)
        .frame(height: 54)
    }
}
