import Charts
import SwiftUI

/// How much room a page has next to the sidebar and the panel. Smaller pages drop their less important columns.
nonisolated enum PlexDashboardPageSize {
    case narrow, compact, regular

    init(width: CGFloat) {
        self = width < 560 ? .narrow : width < 760 ? .compact : .regular
    }
}

extension EnvironmentValues {
    @Entry var plexDashboardPageSize = PlexDashboardPageSize.regular
    /// Whether the arrow keys move the selection of the list right now.
    @Entry var isPlexDashboardListFocused = false
}

extension PlexDashboardMediaKind {
    /// One color per media type on every page, checked for contrast and color-blind separation.
    var color: Color {
        switch self {
        case .movie: Color(hex: "5B8DEF")
        case .episode: Color(hex: "F0436A")
        case .track: Color(hex: "C98F1B")
        case .other: Color(nsColor: .systemGray)
        }
    }

    /// What one ranked title of this type is.
    var titleLabel: String {
        switch self {
        case .movie: String(localized: "plex.dashboard.item.movie")
        case .episode: String(localized: "plex.dashboard.item.show")
        case .track: String(localized: "plex.dashboard.item.artist")
        case .other: title
        }
    }

    /// The number of episodes or tracks; nothing for media that has no parts.
    func itemCount(_ count: Int) -> String? {
        switch self {
        case .episode: String(localized: "plex.dashboard.episodes \(count)")
        case .track: String(localized: "plex.dashboard.tracks \(count)")
        case .movie, .other: nil
        }
    }
}

extension Color {
    /// Secondary text that stays readable on cards, selected rows and the panel.
    static let plexQuiet = Color.white.opacity(0.62)
    static let plexServer = Color(hex: "2BB39A")
}

enum PlexDashboardDates {
    /// "Today" and "Yesterday" in the system's words, a weekday or date for older days.
    static func relative(_ date: Date, otherwise format: Date.FormatStyle) -> String {
        let calendar = Calendar.current
        guard calendar.isDateInToday(date) || calendar.isDateInYesterday(date) else { return date.formatted(format) }
        return relativeFormatter.string(from: date)
    }

    /// Day and month, with the year only when it is not the current one.
    static func day(_ date: Date, month: Date.FormatStyle.Symbol.Month = .abbreviated) -> String {
        let format = Date.FormatStyle.dateTime.day().month(month)
        return date
            .formatted(Calendar.current.isDate(date, equalTo: Date(), toGranularity: .year) ? format : format.year())
    }

    private static let relativeFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        formatter.timeStyle = .none
        formatter.doesRelativeDateFormatting = true
        return formatter
    }()
}

/// The filter that names what a page shows is its heading.
struct PlexDashboardPeriodHeading: View {
    @Binding var period: PlexDashboardPeriod
    var includesAll = false
    let detail: String

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Menu {
                Picker("plex.dashboard.period", selection: $period) {
                    ForEach(PlexDashboardPeriod.allCases.filter { includesAll || $0 != .all }, id: \.self) { period in
                        Text(period.title).tag(period)
                    }
                }
                .pickerStyle(.inline)
                .labelsHidden()
            } label: {
                HStack(spacing: 5) {
                    Text(period.title).font(.title2.weight(.semibold))
                    Image(systemName: "chevron.down")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Color.plexQuiet)
                }
                .contentShape(.rect)
            }
            .menuStyle(.button)
            .buttonStyle(.plain)
            .menuIndicator(.hidden)
            .fixedSize()
            .accessibilityLabel("plex.dashboard.period")
            .accessibilityValue(period.title)
            Text(detail).font(.callout).foregroundStyle(Color.plexQuiet).lineLimit(1)
        }
    }
}

/// The heading of a page with its filters, which move below the heading when the page is narrow.
struct PlexDashboardHeader<Heading: View, Filters: View>: View {
    @Environment(\.plexDashboardPageSize) private var pageSize
    let note: LocalizedStringKey?
    @ViewBuilder let heading: Heading
    @ViewBuilder let filters: Filters

    var body: some View {
        let layout = pageSize == .narrow
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
            : AnyLayout(HStackLayout(spacing: 8))
        VStack(alignment: .leading, spacing: 6) {
            layout {
                heading.frame(maxWidth: .infinity, alignment: .leading)
                HStack(spacing: 8) { filters }.labelsHidden().fixedSize()
            }
            if let note {
                Text(note).font(.callout).foregroundStyle(Color.plexQuiet)
            }
        }
        .padding(.horizontal, 24)
        .padding(.top, 12)
        .padding(.bottom, 14)
    }
}

/// A small bar per day or week. The bars of a media type share one scale, so its titles compare at a glance.
struct PlexDashboardStrip: View {
    let bars: [PlexDashboardBucket]
    let peak: Int
    let color: Color

    var body: some View {
        Canvas { context, size in
            guard !bars.isEmpty else { return }
            let step = size.width / CGFloat(bars.count)
            let width = min(6, step * 0.62)
            for (index, bar) in bars.enumerated() {
                let isEmpty = bar.plays == 0
                let height = isEmpty ? 2 : max(5, size.height * CGFloat(bar.plays) / CGFloat(max(1, peak)))
                let rect = CGRect(
                    x: CGFloat(index) * step + (step - width) / 2,
                    y: size.height - height,
                    width: width,
                    height: height,
                )
                context.fill(
                    Path(roundedRect: rect, cornerRadius: isEmpty ? 1 : min(2, width / 2)),
                    with: isEmpty ? .style(.quaternary) : .color(color),
                )
            }
        }
        .accessibilityHidden(true)
    }
}

/// Plays over time, one bar per bucket. The bar with the most plays carries its number.
struct PlexDashboardPlaysChart: View {
    let bars: [PlexDashboardBucket]
    let color: Color
    /// The bar that holds the selected entry stands out from the others.
    var highlighted: Date?
    /// The plays before the oldest loaded one are missing from the first bar.
    var isFirstBarPartial = false
    var onSelect: ((PlexDashboardBucket) -> Void)?
    @State private var hoveredDate: Date?

    /// Looked up in the current bars, which change under a resting pointer when more plays load.
    private var hovered: PlexDashboardBucket? {
        hoveredDate.flatMap(bar(on:))
    }

    var body: some View {
        if let onSelect {
            chart.accessibilityRepresentation {
                // The tap on a bar as a button for VoiceOver.
                ForEach(bars.filter { $0.plays > 0 }) { bar in
                    Button { onSelect(bar) } label: {
                        Text(PlexDashboardDates.day(bar.start, month: .wide))
                        Text("plex.dashboard.plays \(bar.plays)")
                    }
                }
            }
        } else {
            chart
        }
    }

    private var chart: some View {
        let most = bars.map(\.plays).max() ?? 0
        let peak = bars.last { $0.plays == most }
        let top = max(1, most)
        return Chart(bars) { bar in
            // A gap on both sides, whether the bar covers a day or a month.
            let gap = bar.end.timeIntervalSince(bar.start) * 0.16
            RectangleMark(
                xStart: .value("Start", bar.start.addingTimeInterval(gap)),
                xEnd: .value("End", bar.end.addingTimeInterval(-gap)),
                yStart: .value("Baseline", 0),
                yEnd: .value("Plays", bar.plays),
            )
            .foregroundStyle(style(bar))
            .cornerRadius(2)
            .annotation(position: .top, spacing: 2, overflowResolution: .init(x: .fit(to: .chart))) {
                if bar == peak, bar.plays > 0, hovered == nil {
                    label(bar.plays.formatted())
                }
            }
            .accessibilityLabel(PlexDashboardDates.day(bar.start, month: .wide))
            .accessibilityValue(String(localized: "plex.dashboard.plays \(bar.plays)"))
        }
        // Room for the number above the highest bar.
        .chartYScale(domain: 0 ... Double(top) * 1.3)
        .chartYAxis {
            AxisMarks(values: Set([0, top / 2, top]).sorted()) { _ in
                AxisGridLine()
                AxisValueLabel()
            }
        }
        .chartXAxis {
            AxisMarks(values: .automatic(desiredCount: 4)) { _ in
                AxisValueLabel(format: .dateTime.day().month(.abbreviated))
            }
        }
        // The date and plays of the bar under the pointer, above all bars.
        .overlay(alignment: .topLeading) {
            if let hovered {
                label([
                    PlexDashboardDates.day(hovered.start),
                    String(localized: "plex.dashboard.plays \(hovered.plays)"),
                ].joined(separator: " · "))
            }
        }
        .chartOverlay { proxy in
            GeometryReader { geometry in
                Color.clear
                    .contentShape(.rect)
                    .onContinuousHover { phase in
                        if case let .active(location) = phase {
                            hoveredDate = date(at: location, proxy: proxy, geometry: geometry)
                        } else {
                            hoveredDate = nil
                        }
                    }
                    .onTapGesture { location in
                        if let date = date(at: location, proxy: proxy, geometry: geometry), let bar = bar(on: date),
                           bar.plays > 0
                        {
                            onSelect?(bar)
                        }
                    }
            }
        }
    }

    private func label(_ text: String) -> some View {
        Text(text).font(.caption).monospacedDigit().foregroundStyle(Color.plexQuiet)
    }

    private func style(_ bar: PlexDashboardBucket) -> Color {
        if let highlighted, bar.start <= highlighted, highlighted < bar.end {
            return .white
        }
        return color.opacity(isFirstBarPartial && bar == bars.first ? 0.45 : 1)
    }

    private func date(at location: CGPoint, proxy: ChartProxy, geometry: GeometryProxy) -> Date? {
        guard let frame = proxy.plotFrame else { return nil }
        return proxy.value(atX: location.x - geometry[frame].minX, as: Date.self)
    }

    private func bar(on date: Date) -> PlexDashboardBucket? {
        bars.first { $0.start <= date && date < $0.end }
    }
}

/// Overlapping avatars keep every row one line high; the names are in the tooltip.
struct PlexDashboardAvatarStack: View {
    let model: PlexDashboardViewModel
    let accountIDs: [String]
    var size: CGFloat = 22
    private let visibleCount = 4

    var body: some View {
        HStack(spacing: -5) {
            ForEach(accountIDs.prefix(visibleCount), id: \.self) { id in
                PlexDashboardAvatar(url: model.userAvatar(id), size: size)
                    .padding(1.5)
                    .background(Color(nsColor: .windowBackgroundColor), in: .circle)
            }
            if accountIDs.count > visibleCount {
                Text(verbatim: "+\(accountIDs.count - visibleCount)")
                    .font(.caption)
                    .foregroundStyle(Color.plexQuiet)
                    .padding(.leading, 8)
            }
        }
        .help(model.userNames(accountIDs))
    }
}

extension PlexDashboardViewModel {
    func userNames(_ ids: [String]) -> String {
        ids.map { userName($0) }.formatted(.list(type: .and))
    }
}

extension View {
    func plexDashboardCard(isSelected: Bool = false) -> some View {
        background(.quinary, in: .rect(cornerRadius: 12))
            .overlay {
                if isSelected {
                    RoundedRectangle(cornerRadius: 12).strokeBorder(Color.accentColor, lineWidth: 2)
                }
            }
    }

    /// An entry of a list: a click selects it, a double click or Return opens it. Native lists turn a focused
    /// selection into the accent color, which hides the colors of the media types.
    func plexDashboardEntry(
        isSelected: Bool,
        cornerRadius: CGFloat = 8,
        select: @escaping () -> Void,
        open: (() -> Void)?,
    ) -> some View {
        modifier(PlexDashboardEntry(isSelected: isSelected, cornerRadius: cornerRadius, select: select, open: open))
    }

    /// Moves the selection of a list with the arrow keys and opens it with Return. With Option, the arrow keys call
    /// `jump` with -1 or 1, for lists with sections.
    func plexDashboardKeyboard(
        ids: @escaping () -> [String],
        current: String?,
        select: @escaping (String) -> Void,
        open: @escaping () -> Void,
        jump: ((Int) -> Void)? = nil,
    ) -> some View {
        modifier(PlexDashboardKeyboard(ids: ids, current: current, select: select, open: open, jump: jump))
    }
}

private struct PlexDashboardEntry: ViewModifier {
    @Environment(\.isPlexDashboardListFocused) private var isListFocused
    let isSelected: Bool
    let cornerRadius: CGFloat
    let select: () -> Void
    let open: (() -> Void)?

    func body(content: Content) -> some View {
        content
            .background(
                isSelected ? Color(nsColor: .unemphasizedSelectedContentBackgroundColor) : .clear,
                in: .rect(cornerRadius: cornerRadius),
            )
            .overlay {
                if isSelected, isListFocused {
                    RoundedRectangle(cornerRadius: cornerRadius).strokeBorder(.white.opacity(0.3))
                }
            }
            .contentShape(.rect)
            .onTapGesture(perform: select)
            .simultaneousGesture(TapGesture(count: 2).onEnded { open?() })
            .contextMenu {
                if let open {
                    Button("media.quickActions.showDetails", action: open)
                }
            }
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
            .accessibilityAction(.default, select)
            .accessibilityActions {
                if let open {
                    Button("media.quickActions.showDetails", action: open)
                }
            }
    }
}

private struct PlexDashboardKeyboard: ViewModifier {
    @FocusState private var isFocused: Bool
    let ids: () -> [String]
    let current: String?
    let select: (String) -> Void
    let open: () -> Void
    let jump: ((Int) -> Void)?

    func body(content: Content) -> some View {
        content
            .focusable()
            .focused($isFocused)
            .focusEffectDisabled()
            .environment(\.isPlexDashboardListFocused, isFocused)
            .simultaneousGesture(TapGesture().onEnded { isFocused = true })
            .onKeyPress(.return) {
                open()
                return .handled
            }
            .onKeyPress(keys: [.upArrow, .downArrow]) { press in
                let step = press.key == .upArrow ? -1 : 1
                if press.modifiers.contains(.option), let jump {
                    jump(step)
                    return .handled
                }
                let ids = ids()
                guard let current, let index = ids.firstIndex(of: current) else { return .ignored }
                let next = index + step
                guard ids.indices.contains(next) else { return .ignored }
                select(ids[next])
                return .handled
            }
    }
}

/// A titled part of the panel.
struct PlexInspectorSection<Content: View>: View {
    let title: String
    var detail: String?
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Text(title).font(.headline).accessibilityAddTraits(.isHeader)
                Spacer()
                if let detail {
                    Text(detail).font(.callout).foregroundStyle(Color.plexQuiet)
                }
            }
            content
        }
    }
}

/// Poster, title and the way to the detail page at the top of the panel.
struct PlexInspectorHeader: View {
    let media: PlexDashboardPlay
    let subtitle: String?
    let repository: PlexDashboardRepository
    let onOpen: (() -> Void)?

    var body: some View {
        HStack(alignment: .bottom, spacing: 14) {
            PlexDashboardPoster(path: media.thumb, repository: repository, width: 88)
            VStack(alignment: .leading, spacing: 4) {
                Text(media.title).font(.title3.weight(.semibold)).lineLimit(3)
                if let subtitle {
                    Text(subtitle).foregroundStyle(Color.plexQuiet).lineLimit(2)
                }
                if let onOpen {
                    Button("media.quickActions.showDetails", action: onOpen).padding(.top, 6)
                }
            }
        }
    }
}
