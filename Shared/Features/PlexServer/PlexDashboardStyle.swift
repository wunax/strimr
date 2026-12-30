#if os(iOS) || os(macOS)
    import SwiftUI

    extension PlexDashboardMediaKind {
        /// One color per media type on every page, checked for contrast and color-blind separation.
        var color: Color {
            switch self {
            case .movie: Color(hex: "5B8DEF")
            case .episode: Color(hex: "F0436A")
            case .track: Color(hex: "C98F1B")
            case .other: .gray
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
        // Secondary text that stays readable on cards, selected rows and the panel.
        #if os(macOS)
            static let plexQuiet = Color.white.opacity(0.62)
        #else
            static let plexQuiet = Color.secondary
        #endif
        static let plexServer = Color(hex: "2BB39A")
    }

    enum PlexDashboardDates {
        /// "Today" and "Yesterday" in the system's words, a weekday or date for older days.
        static func relative(_ date: Date, otherwise format: Date.FormatStyle) -> String {
            let calendar = Calendar.current
            guard calendar.isDateInToday(date) || calendar.isDateInYesterday(date)
            else { return date.formatted(format) }
            return relativeFormatter.string(from: date)
        }

        /// Day and month, with the year only when it is not the current one.
        static func day(_ date: Date, month: Date.FormatStyle.Symbol.Month = .abbreviated) -> String {
            let format = Date.FormatStyle.dateTime.day().month(month)
            return date
                .formatted(Calendar.current.isDate(date, equalTo: Date(), toGranularity: .year) ? format : format
                    .year())
        }

        private static let relativeFormatter: DateFormatter = {
            let formatter = DateFormatter()
            formatter.dateStyle = .medium
            formatter.timeStyle = .none
            formatter.doesRelativeDateFormatting = true
            return formatter
        }()
    }

    /// Overlapping avatars keep every row one line high; the names are in the tooltip.
    struct PlexDashboardAvatarStack: View {
        let model: PlexDashboardViewModel
        let accountIDs: [String]
        var size: CGFloat = 22
        private let visibleCount = 4

        /// The page behind the avatars, which shows as a gap between them.
        private static var gap: Color {
            #if os(macOS)
                Color(nsColor: .windowBackgroundColor)
            #else
                Color(uiColor: .secondarySystemGroupedBackground)
            #endif
        }

        var body: some View {
            HStack(spacing: -5) {
                ForEach(accountIDs.prefix(visibleCount), id: \.self) { id in
                    PlexDashboardAvatar(url: model.userAvatar(id), size: size)
                        .padding(1.5)
                        .background(Self.gap, in: .circle)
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
#endif
