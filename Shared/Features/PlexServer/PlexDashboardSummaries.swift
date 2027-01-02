#if os(iOS) || os(macOS)
    import Foundation

    extension PlexDashboardPlay {
        /// What the rankings count: the movie, show or artist. A play without one stands for itself.
        var titleID: String {
            "\(kind.rawValue)|\(groupKey.isEmpty ? id : groupKey)"
        }
    }

    struct PlexDashboardCount: Identifiable, Equatable {
        let id: String
        let label: String
        let count: Int
    }

    /// What the plays of one title say about it. The counts are kept instead of the plays, which can be thousands.
    struct PlexDashboardPlaySummary {
        let plays: Int
        let lastPlayed: Date?
        let playsPerDay: [Date: Int]
        /// Account ids, the most active first.
        let users: [PlexDashboardCount]
        /// Episodes or tracks, the most played first.
        let items: [PlexDashboardCount]
        /// The last few plays, newest first.
        let recent: [PlexDashboardPlay]

        init(_ plays: [PlexDashboardPlay], calendar: Calendar = .current, recentCount: Int = 5) {
            self.plays = plays.count
            lastPlayed = plays.compactMap(\.viewedAt).max()
            playsPerDay = Dictionary(plays.compactMap { play in
                play.viewedAt.map { (calendar.startOfDay(for: $0), 1) }
            }, uniquingKeysWith: +)
            users = Self.counts(plays.compactMap { play in play.accountID.map { ($0, "") } })
            items = Self.counts(plays.compactMap { play in
                play.ratingKey.isEmpty ? nil : (play.ratingKey, play.subtitle ?? play.title)
            })
            recent = Array(plays.sorted { ($0.viewedAt ?? .distantPast) > ($1.viewedAt ?? .distantPast) }
                .prefix(recentCount))
        }

        private static func counts(_ values: [(id: String, label: String)]) -> [PlexDashboardCount] {
            Dictionary(grouping: values, by: \.id)
                .map { PlexDashboardCount(id: $0, label: $1[0].label, count: $1.count) }
                .sorted { left, right in
                    guard left.count == right.count else { return left.count > right.count }
                    let order = left.label.localizedStandardCompare(right.label)
                    return order == .orderedSame ? left.id < right.id : order == .orderedAscending
                }
        }
    }

    /// Episodes of one show, or tracks of one artist, that one user played in a row. Any other play is a run of one.
    struct PlexDashboardRun: Identifiable {
        /// Newest first, never empty.
        let plays: [PlexDashboardPlay]

        var latest: PlexDashboardPlay {
            plays[0]
        }

        /// Loading older plays only extends a run at its other end, so the newest play identifies it.
        var id: String {
            latest.id
        }

        /// The episodes or tracks in the order they were played, such as "S2 · E4, E5".
        var subtitle: String? {
            guard plays.count > 1 else { return latest.subtitle }
            var seasons: [(season: String, episodes: [String])] = []
            var names: [String] = []
            var seenEpisodes: Set<String> = []
            var seenNames: Set<String> = []
            for play in plays.reversed() {
                if let season = play.season, let episode = play.episode {
                    if seasons.last?.season != season {
                        seasons.append((season, []))
                    }
                    if seenEpisodes.insert("\(seasons.count)|\(episode)").inserted {
                        seasons[seasons.count - 1].episodes.append(episode)
                    }
                } else if let name = play.subtitle, seenNames.insert(name).inserted {
                    names.append(name)
                }
            }
            let numbered = seasons.map { season, episodes in
                "S\(season) · " + episodes.map { "E\($0)" }.joined(separator: ", ")
            }
            return (numbered + names).joined(separator: ", ")
        }

        /// What opens for the run: its episode or movie, or the show when it holds several episodes.
        var detailKey: String? {
            guard latest.canOpenDetail else { return nil }
            let isSingleItem = Set(plays.map(\.ratingKey)).count == 1
            return isSingleItem || latest.groupKey.isEmpty ? latest.ratingKey : latest.groupKey
        }
    }

    struct PlexDashboardHistoryDay: Identifiable {
        /// The start of the day, or nothing for plays without a date.
        let date: Date?
        let plays: [PlexDashboardPlay]
        let runs: [PlexDashboardRun]

        var id: Date {
            date ?? .distantPast
        }

        /// Longer pauses start a new run, so a morning and an evening episode stay apart.
        static let longestPause: TimeInterval = 2 * 3600

        /// Days and their runs, newest first.
        static func days(of plays: [PlexDashboardPlay], calendar: Calendar = .current) -> [Self] {
            Dictionary(grouping: plays) { $0.viewedAt.map(calendar.startOfDay(for:)) }
                .map { date, plays in
                    let plays = newestFirst(plays)
                    return Self(date: date, plays: plays, runs: runs(of: plays))
                }
                .sorted { $0.id > $1.id }
        }

        /// Another user's play in between does not end a run; another title of the same user does. A play without a
        /// known user or show stays alone, since two of them need not belong together.
        private static func runs(of plays: [PlexDashboardPlay]) -> [PlexDashboardRun] {
            var runs: [[PlexDashboardPlay]] = []
            var latestRun: [String: Int] = [:]
            for play in plays {
                guard let user = play.accountID else {
                    runs.append([play])
                    continue
                }
                if play.kind == .episode || play.kind == .track, !play.groupKey.isEmpty,
                   let index = latestRun[user], let previous = runs[index].last, previous.titleID == play.titleID,
                   let later = previous.viewedAt, let earlier = play.viewedAt,
                   later.timeIntervalSince(earlier) <= longestPause
                {
                    runs[index].append(play)
                } else {
                    latestRun[user] = runs.count
                    runs.append([play])
                }
            }
            return runs.map(PlexDashboardRun.init)
        }

        private static func newestFirst(_ plays: [PlexDashboardPlay]) -> [PlexDashboardPlay] {
            plays.enumerated().sorted {
                let (left, right) = ($0.element.viewedAt ?? .distantPast, $1.element.viewedAt ?? .distantPast)
                return left == right ? $0.offset < $1.offset : left > right
            }.map(\.element)
        }
    }

    /// One bar of a plays chart. Long spans are drawn by week or month, so the bars stay wide enough to read.
    struct PlexDashboardBucket: Identifiable, Equatable {
        enum Unit: Equatable {
            case day, week, month

            /// `mostDays` is how many daily bars the chart has room for.
            init(days: Int, mostDays: Int = 45) {
                self = days <= mostDays ? .day : days <= mostDays * 7 ? .week : .month
            }
        }

        let start: Date
        let end: Date
        let plays: Int

        var id: Date {
            start
        }

        /// The empty buckets from `start` through the day of `end`. Weeks count back from the last day, so the newest
        /// bar is a full week.
        static func scale(
            from start: Date,
            through end: Date,
            unit: Unit,
            calendar: Calendar = .current,
        ) -> [Self] {
            let first = calendar.startOfDay(for: start)
            guard let limit = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: end)), first < limit
            else { return [] }
            var buckets: [Self] = []
            var end = limit
            while end > first {
                let previous: Date? = switch unit {
                case .day: calendar.date(byAdding: .day, value: -1, to: end)
                case .week: calendar.date(byAdding: .day, value: -7, to: end)
                case .month: calendar.dateInterval(of: .month, for: end.addingTimeInterval(-1))?.start
                }
                guard let previous, previous < end else { break }
                buckets.append(Self(start: max(previous, first), end: end, plays: 0))
                end = previous
            }
            return buckets.reversed()
        }

        /// The buckets of `scale` with the plays of each. Days outside of the scale are left out.
        static func buckets(of playsPerDay: [Date: Int], on scale: [Self]) -> [Self] {
            var counts = [Int](repeating: 0, count: scale.count)
            for (day, count) in playsPerDay {
                if let index = scale.lastIndex(where: { $0.start <= day }), day < scale[index].end {
                    counts[index] += count
                }
            }
            return zip(scale, counts).map { Self(start: $0.start, end: $0.end, plays: $1) }
        }
    }

    extension PlexDashboardPeriod {
        /// The bars that show the plays of a title in this period, still empty.
        func bucketScale(at now: Date) -> [PlexDashboardBucket] {
            guard let start = start(at: now) else { return [] }
            return PlexDashboardBucket.scale(from: start, through: now, unit: .init(days: rawValue))
        }
    }

    /// What the loaded history adds up to. Titles are summed up once, when one of their plays is selected.
    final class PlexDashboardHistorySummary {
        let days: [PlexDashboardHistoryDay]
        /// The loaded plays per bar of the history chart.
        let bars: [PlexDashboardBucket]
        /// The same span in bars that fit the panel, still empty.
        let titleScale: [PlexDashboardBucket]
        /// The days belong to its time zone.
        let calendar: Calendar
        private let plays: [PlexDashboardPlay]
        private var titles: [String: PlexDashboardPlaySummary] = [:]

        init(_ plays: [PlexDashboardPlay], now: Date = Date(), calendar: Calendar = .current) {
            self.plays = plays
            self.calendar = calendar
            days = PlexDashboardHistoryDay.days(of: plays, calendar: calendar)
            let counts = Dictionary(uniqueKeysWithValues: days.compactMap { day in
                day.date.map { ($0, day.plays.count) }
            })
            guard let first = counts.keys.min(), let last = counts.keys.max() else {
                bars = []
                titleScale = []
                return
            }
            let end = max(last, now)
            let span = calendar.dateComponents([.day], from: first, to: end).day ?? 0
            let unit = PlexDashboardBucket.Unit(days: span + 1, mostDays: 120)
            titleScale = PlexDashboardBucket.scale(
                from: first,
                through: end,
                unit: .init(days: span + 1),
                calendar: calendar,
            )
            bars = PlexDashboardBucket.buckets(
                of: counts,
                on: PlexDashboardBucket.scale(from: first, through: end, unit: unit, calendar: calendar),
            )
        }

        func title(_ id: String) -> PlexDashboardPlaySummary {
            if let title = titles[id] {
                return title
            }
            let title = PlexDashboardPlaySummary(plays.filter { $0.titleID == id }, calendar: calendar)
            titles[id] = title
            return title
        }
    }

#endif
