import Charts
import SwiftUI

/// What runs on the server right now, how busy it is, and what was watched in the period.
struct PlexDashboardPage: View {
    @Bindable var model: PlexDashboardViewModel
    @Binding var streamID: String?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                PlexNowPlayingSection(model: model, streamID: $streamID)
                PlexServerLoadSection(model: model)
                PlexWatchingTimeSection(model: model)
                if model.errors[.users] != nil || model.errors[.libraries] != nil {
                    Text("plex.dashboard.filtersUnavailable").font(.callout).foregroundStyle(Color.plexQuiet)
                }
            }
            .padding(.horizontal, 24)
            .padding(.top, 12)
            .padding(.bottom, 24)
            .frame(maxWidth: 1600)
            .frame(maxWidth: .infinity)
        }
    }
}

private struct PlexDashboardSection<Content: View>: View {
    let title: LocalizedStringKey
    let detail: String?
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text(title).font(.title2.weight(.semibold)).accessibilityAddTraits(.isHeader)
                Spacer()
                if let detail {
                    Text(detail).font(.callout).monospacedDigit().foregroundStyle(Color.plexQuiet)
                }
            }
            content
        }
    }
}

/// An error, a missing value or a running request in place of a card's content.
private struct PlexCardStatus: View {
    let message: String?
    let symbol: String

    var body: some View {
        Group {
            if let message {
                Label(message, systemImage: symbol).font(.callout).foregroundStyle(Color.plexQuiet)
            } else {
                ProgressView().controlSize(.small)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

private struct PlexNowPlayingSection: View {
    @Environment(\.plexDashboardPageSize) private var pageSize
    let model: PlexDashboardViewModel
    @Binding var streamID: String?

    var body: some View {
        PlexDashboardSection(title: "plex.dashboard.nowPlaying", detail: updated) {
            if let error = model.errors[.sessions] {
                PlexCardStatus(message: error, symbol: "wifi.exclamationmark").frame(height: 96).plexDashboardCard()
            } else if !model.sessions.isEmpty {
                LazyVGrid(columns: columns, spacing: 14) {
                    ForEach(model.sessions, id: \.streamID) { stream in
                        let isSelected = stream.streamID == streamID
                        Button { streamID = isSelected ? nil : stream.streamID } label: {
                            PlexStreamCard(model: model, stream: stream, isSelected: isSelected)
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(isSelected ? .isSelected : [])
                    }
                }
            } else {
                PlexCardStatus(
                    message: model.updatedAt == nil ? nil : String(localized: "plex.dashboard.noStreams"),
                    symbol: "play.rectangle",
                )
                .frame(height: 96)
                .plexDashboardCard()
            }
        }
    }

    private var updated: String? {
        model.updatedAt.map {
            String(localized: "plex.dashboard.updated \($0.formatted(date: .omitted, time: .standard))")
        }
    }

    private var columns: [GridItem] {
        let count = switch pageSize {
        case .regular: 3
        case .compact: 2
        case .narrow: 1
        }
        return Array(repeating: GridItem(.flexible(), spacing: 14), count: count)
    }
}

private struct PlexStreamCard: View {
    let model: PlexDashboardViewModel
    let stream: PlexDashboardPlay
    let isSelected: Bool

    var body: some View {
        HStack(spacing: 14) {
            PlexDashboardPoster(path: stream.thumb, repository: model.repository, width: 80)
            VStack(alignment: .leading, spacing: 3) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(stream.title).font(.headline)
                    Spacer(minLength: 0)
                    Image(systemName: isSelected ? "info.circle.fill" : "info.circle")
                        .foregroundStyle(isSelected ? Color.accentColor : Color.plexQuiet)
                        .accessibilityHidden(true)
                }
                Text(stream.subtitle ?? " ").font(.callout).foregroundStyle(Color.plexQuiet)
                Spacer(minLength: 0)
                HStack(spacing: 6) {
                    PlexDashboardAvatar(
                        url: model.repository.avatarURL(stream.userThumb) ?? model.userAvatar(stream.accountID),
                        size: 18,
                    )
                    Text(viewer)
                }
                .font(.callout)
                Label(conversion, systemImage: isTranscoding ? "arrow.triangle.2.circlepath" : "play.circle")
                    .labelStyle(.titleAndIcon)
                    .font(.callout)
                    .foregroundStyle(Color.plexQuiet)
                ProgressView(value: stream.progress ?? 0)
                    .controlSize(.small)
                    .tint(stream.state == "paused" ? Color.secondary : Color.accentColor)
                    .accessibilityHidden(true)
                HStack(spacing: 5) {
                    if let state = PlexDashboardFormatting.playbackState(stream.state) {
                        Image(systemName: stream.state == "paused" ? "pause.fill" : "play.fill")
                            .imageScale(.small)
                            .accessibilityHidden(true)
                        Text(state)
                    }
                    Spacer(minLength: 4)
                    Text(stream.detail(.position) ?? "").monospacedDigit().layoutPriority(1)
                }
                .font(.subheadline)
                .foregroundStyle(Color.plexQuiet)
            }
            .lineLimit(1)
        }
        .padding(14)
        .frame(height: 148)
        .plexDashboardCard(isSelected: isSelected)
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
        .accessibilityHint("plex.dashboard.stream.details")
    }

    private var isTranscoding: Bool {
        stream.decision == "transcode"
    }

    private var viewer: String {
        [stream.userName ?? model.userName(stream.accountID), stream.player].compactMap(\.self).joined(separator: " · ")
    }

    private var conversion: String {
        let decision = PlexDashboardFormatting
            .decision(stream.decision) ?? String(localized: "plex.dashboard.directPlay")
        return [decision, isTranscoding ? stream.detail(.videoOutput) : nil].compactMap(\.self).joined(separator: " · ")
    }
}

private struct PlexServerLoadSection: View {
    @Environment(\.plexDashboardPageSize) private var pageSize
    let model: PlexDashboardViewModel

    var body: some View {
        let layout = pageSize == .regular
            ? AnyLayout(HStackLayout(spacing: 14))
            : AnyLayout(VStackLayout(spacing: 14))
        PlexDashboardSection(title: "plex.dashboard.server", detail: String(localized: "plex.dashboard.lastMinutes")) {
            layout {
                card("plex.dashboard.bandwidth", points: model.bandwidth, isPercentage: false, load: .bandwidth)
                card("plex.dashboard.cpu", points: model.cpu, isPercentage: true, load: .resources)
                card("plex.dashboard.memory", points: model.memory, isPercentage: true, load: .resources)
            }
        }
    }

    private func card(
        _ title: LocalizedStringKey,
        points: [PlexDashboardPoint],
        isPercentage: Bool,
        load: PlexDashboardLoad,
    ) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title).font(.headline)
            if let error = model.errors[load] {
                PlexCardStatus(message: error, symbol: "chart.xyaxis.line")
            } else if points.isEmpty {
                PlexCardStatus(
                    message: model.loading.contains(load) && model.updatedAt == nil
                        ? nil : String(localized: "plex.dashboard.noSamples"),
                    symbol: "chart.xyaxis.line",
                )
            } else {
                PlexLiveChart(points: points, isPercentage: isPercentage, updatedAt: model.updatedAt)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .frame(height: 216)
        .plexDashboardCard()
    }
}

/// The current values in large figures and the two minutes that led to them.
private struct PlexLiveChart: View {
    let points: [PlexDashboardPoint]
    let isPercentage: Bool
    let updatedAt: Date?

    private struct Series: Identifiable {
        let id: String
        let color: Color
        let isDashed: Bool
        let latest: Double
    }

    /// In the order the repository emits them. The values of Plex itself lead: its traffic on the local network, and
    /// its own share of the processor and memory.
    private var series: [Series] {
        var names: [String] = []
        for point in points where !names.contains(point.series) {
            names.append(point.series)
        }
        let lead = isPercentage ? String(localized: "plex.dashboard.process") : names.first
        return names.map { name in
            Series(
                id: name,
                color: name == lead ? .plexServer : Color(nsColor: .systemGray),
                isDashed: name != lead,
                latest: points.last { $0.series == name }?.value ?? 0,
            )
        }
    }

    var body: some View {
        let series = series
        let maximum = points.map(\.value).max() ?? 0
        // Megabits per second below one are shown as kilobits, like the current values.
        let scale: Double = !isPercentage && maximum < 1 ? 1000 : 1
        let top = isPercentage ? max(100, maximum) : max(0.1, maximum * 1.1) * scale
        let end = max(updatedAt ?? .distantPast, points.map(\.date).max() ?? .distantPast)
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 20) {
                ForEach(series) { series in
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 6) {
                            line(series)
                            Text(series.id).font(.callout).foregroundStyle(Color.plexQuiet)
                        }
                        Text(formatted(series.latest)).font(.title3.weight(.semibold)).monospacedDigit()
                    }
                    .lineLimit(1)
                    .accessibilityElement(children: .combine)
                }
            }
            Chart(points) { point in
                let style = series.first { $0.id == point.series }
                LineMark(
                    x: .value("Time", point.date),
                    y: .value("Value", point.value * scale),
                    series: .value("Series", point.series),
                )
                .foregroundStyle(style?.color ?? .secondary)
                .lineStyle(StrokeStyle(
                    lineWidth: 2,
                    lineCap: .round,
                    lineJoin: .round,
                    dash: style?.isDashed == true ? [4, 4] : [],
                ))
                .accessibilityLabel(point.series)
                .accessibilityValue(formatted(point.value))
            }
            .chartXScale(domain: end.addingTimeInterval(-120) ... end)
            .chartYScale(domain: 0 ... top)
            .chartPlotStyle { $0.clipped() }
            .chartYAxis {
                AxisMarks(position: .trailing, values: isPercentage ? [0, 50, 100] : [0, top / 2, top]) { value in
                    AxisGridLine()
                    AxisValueLabel {
                        if let value = value.as(Double.self) {
                            Text(value, format: .number.precision(.significantDigits(1 ... 2)))
                        }
                    }
                }
            }
            .chartXAxis {
                AxisMarks(values: [-120.0, -60, 0].map { end.addingTimeInterval($0) }) { value in
                    AxisValueLabel(anchor: value.index == 0 ? .topLeading : value.index == 1 ? .top : .topTrailing) {
                        if value.index == 2 {
                            Text("plex.dashboard.now")
                        } else {
                            Text("plex.dashboard.minutesAgo \(2 - value.index)")
                        }
                    }
                }
            }
        }
    }

    private func line(_ series: Series) -> some View {
        Path { path in
            path.move(to: CGPoint(x: 0, y: 1))
            path.addLine(to: CGPoint(x: 16, y: 1))
        }
        .stroke(series.color, style: StrokeStyle(lineWidth: 2, dash: series.isDashed ? [4, 2] : []))
        .frame(width: 16, height: 2)
        .accessibilityHidden(true)
    }

    private func formatted(_ value: Double) -> String {
        isPercentage
            ? (value / 100).formatted(.percent.precision(.fractionLength(1)))
            : PlexDashboardFormatting.bandwidth(value)
    }
}

private struct PlexWatchingTimeSection: View {
    @Environment(\.plexDashboardPageSize) private var pageSize
    @Bindable var model: PlexDashboardViewModel

    var body: some View {
        let kinds = PlexDashboardMediaKind.chartOrder.filter { kind in
            model.activity.contains { $0.kind == kind && $0.duration > 0 }
        }
        let layout = pageSize == .regular
            ? AnyLayout(HStackLayout(alignment: .top, spacing: 14))
            : AnyLayout(VStackLayout(spacing: 14))
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 14) {
                PlexDashboardPeriodHeading(period: $model.period, detail: total)
                Spacer(minLength: 0)
                if pageSize != .narrow {
                    ForEach(kinds, id: \.self) { kind in
                        HStack(spacing: 5) {
                            RoundedRectangle(cornerRadius: 2).fill(kind.color).frame(width: 9, height: 9)
                            Text(kind.title)
                        }
                        .font(.callout)
                        .foregroundStyle(Color.plexQuiet)
                    }
                }
            }
            if let error = model.errors[.activity] {
                PlexCardStatus(message: error, symbol: "chart.bar.xaxis").frame(height: 160).plexDashboardCard()
            } else if model.activity.isEmpty {
                PlexCardStatus(
                    message: model.loading.contains(.activity) ? nil : String(localized: "plex.dashboard.noActivity"),
                    symbol: "chart.bar.xaxis",
                )
                .frame(height: 160)
                .plexDashboardCard()
            } else {
                layout {
                    PlexWatchingTimeChart(activity: model.activity, period: model.period, kinds: kinds)
                        .padding(16)
                        .frame(height: 312)
                        .plexDashboardCard()
                    PlexTopUsersCard(model: model)
                        .frame(maxWidth: pageSize == .regular ? 340 : .infinity)
                }
            }
        }
    }

    private var total: String {
        guard !model.activity.isEmpty else { return "" }
        let duration = PlexDashboardFormatting.duration(model.activity.reduce(0) { $0 + $1.duration })
        return String(localized: "plex.dashboard.watchingTime \(duration)")
    }
}

private extension PlexDashboardMediaKind {
    static let chartOrder: [Self] = [.episode, .movie, .track, .other]
}

private struct PlexWatchingTimeChart: View {
    let activity: [PlexDashboardActivity]
    let period: PlexDashboardPeriod
    let kinds: [PlexDashboardMediaKind]

    private struct Bar: Identifiable {
        let day: Date
        let kind: PlexDashboardMediaKind
        let duration: TimeInterval

        var id: String {
            "\(day.timeIntervalSince1970)|\(kind.rawValue)"
        }
    }

    /// Ordered by media type, so the types stack in the same order every day.
    private var bars: [Bar] {
        let calendar = Calendar.current
        return kinds.flatMap { kind in
            Dictionary(grouping: activity.filter { $0.kind == kind && $0.duration > 0 }) {
                calendar.startOfDay(for: $0.date)
            }
            .map { day, rows in Bar(day: day, kind: kind, duration: rows.reduce(0) { $0 + $1.duration }) }
            .sorted { $0.day < $1.day }
        }
    }

    var body: some View {
        let today = Calendar.current.startOfDay(for: Date())
        let end = Calendar.current.date(byAdding: .day, value: 1, to: today) ?? today
        Chart(bars) { bar in
            BarMark(x: .value("Date", bar.day, unit: .day), y: .value("Hours", bar.duration / 3600))
                .foregroundStyle(bar.kind.color)
                .accessibilityLabel("\(PlexDashboardDates.day(bar.day, month: .wide)), \(bar.kind.title)")
                .accessibilityValue(PlexDashboardFormatting.duration(bar.duration))
        }
        .chartXScale(domain: (period.start ?? today) ... end)
        .chartYAxis {
            AxisMarks(values: .automatic(desiredCount: 4)) { value in
                AxisGridLine()
                AxisValueLabel {
                    if let hours = value.as(Double.self) {
                        Text(hours == 0 ? "0" : PlexDashboardFormatting.duration(hours * 3600))
                    }
                }
            }
        }
        .chartXAxis {
            AxisMarks(values: .automatic(desiredCount: 6)) { _ in
                AxisValueLabel(format: .dateTime.day().month(.abbreviated))
            }
        }
    }
}

private struct PlexTopUsersCard: View {
    let model: PlexDashboardViewModel
    @State private var showsAll = false
    /// As many as fit next to the chart.
    private let shortCount = 5

    var body: some View {
        let users = model.topUsers
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("plex.dashboard.topUsers").font(.headline).accessibilityAddTraits(.isHeader)
                Spacer()
                if users.count > shortCount {
                    Button(showsAll ? "common.actions.showLess" : "plex.dashboard.showAll") { showsAll.toggle() }
                        .buttonStyle(.link)
                }
            }
            .frame(height: 24)
            ForEach(showsAll ? users : Array(users.prefix(shortCount))) { user in
                PlexTopUserRow(
                    name: model.userName(user.id),
                    avatar: model.userAvatar(user.id),
                    user: user,
                    longest: users.first?.duration ?? 0,
                )
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, minHeight: 312, alignment: .top)
        .plexDashboardCard()
    }
}

private struct PlexTopUserRow: View {
    let name: String
    let avatar: URL?
    let user: PlexDashboardTopUser
    let longest: TimeInterval

    var body: some View {
        HStack(spacing: 10) {
            PlexDashboardAvatar(url: avatar)
            VStack(alignment: .leading, spacing: 5) {
                HStack {
                    Text(name)
                    Spacer()
                    Text("plex.dashboard.plays \(user.plays)").foregroundStyle(Color.plexQuiet)
                    Text(PlexDashboardFormatting.duration(user.duration))
                        .monospacedDigit()
                        .frame(minWidth: 72, alignment: .trailing)
                }
                .font(.callout)
                .lineLimit(1)
                GeometryReader { geometry in
                    HStack(spacing: 2) {
                        ForEach(kinds, id: \.self) { kind in
                            Capsule().fill(kind.color).frame(
                                width: max(4, geometry.size.width * (user.breakdown[kind] ?? 0) / max(1, longest) - 2),
                            )
                        }
                    }
                }
                .frame(height: 5)
                .accessibilityHidden(true)
            }
        }
        .frame(height: 50)
        .help(breakdown)
        .accessibilityElement(children: .combine)
        .accessibilityValue(breakdown)
    }

    private var kinds: [PlexDashboardMediaKind] {
        PlexDashboardMediaKind.chartOrder.filter { (user.breakdown[$0] ?? 0) > 0 }
    }

    private var breakdown: String {
        kinds.map { "\($0.title): \(PlexDashboardFormatting.duration(user.breakdown[$0] ?? 0))" }
            .joined(separator: "\n")
    }
}
