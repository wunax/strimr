#if os(macOS)
    import Foundation
    @testable import Strimr
    import Testing

    struct PlexDashboardSummariesTests {
        private let calendar: Calendar = {
            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = TimeZone(identifier: "Europe/Zurich")!
            return calendar
        }()

        @Test func `episodes watched in a row are one run, even with another user in between`() {
            let days = PlexDashboardHistoryDay.days(of: [
                play("3", show: "salt", item: "e3", user: "mia", at: "2026-12-29 21:30"),
                play("x", show: "salt", item: "e1", user: "jonas", at: "2026-12-29 21:00"),
                play("2", show: "salt", item: "e2", user: "mia", at: "2026-12-29 20:40"),
                play("1", show: "salt", item: "e1", user: "mia", at: "2026-12-29 19:50"),
            ], calendar: calendar)
            #expect(days.count == 1)
            #expect(days[0].runs.map { $0.plays.map(\.id) } == [["3", "2", "1"], ["x"]])
            #expect(days[0].runs[0].detailKey == "salt")
            #expect(days[0].runs[1].detailKey == "e1")
        }

        @Test func `a long pause, midnight or another title ends a run`() {
            let days = PlexDashboardHistoryDay.days(of: [
                play("6", show: "salt", item: "e6", user: "mia", at: "2026-12-30 00:10"),
                play("5", show: "salt", item: "e5", user: "mia", at: "2026-12-29 23:20"),
                play("4", show: "signal", item: "s1", user: "mia", at: "2026-12-29 22:30"),
                play("3", show: "salt", item: "e4", user: "mia", at: "2026-12-29 21:40"),
                play("2", show: "salt", item: "e3", user: "mia", at: "2026-12-29 09:00"),
            ], calendar: calendar)
            #expect(days.map { $0.runs.map(\.id) } == [["6"], ["5", "4", "3", "2"]])
        }

        @Test func `films, unknown users and unknown shows are never grouped`() {
            let days = PlexDashboardHistoryDay.days(of: [
                play("1", show: "orbit", item: "orbit", user: "mia", at: "2026-12-29 21:00", kind: .movie),
                play("2", show: "orbit", item: "orbit", user: "mia", at: "2026-12-29 20:00", kind: .movie),
                play("3", show: "salt", item: "e2", user: nil, at: "2026-12-29 19:00"),
                play("4", show: "salt", item: "e1", user: nil, at: "2026-12-29 18:30"),
                play("5", show: "", item: "e2", user: "mia", at: "2026-12-29 12:00"),
                play("6", show: "", item: "e1", user: "mia", at: "2026-12-29 11:30"),
            ], calendar: calendar)
            #expect(days[0].runs.map(\.plays.count) == [1, 1, 1, 1, 1, 1])
        }

        @Test func `a run names its seasons and episodes in the order they were played`() {
            var plays = [
                play("4", show: "salt", item: "e4", user: "mia", at: "2026-12-29 22:00"),
                play("3", show: "salt", item: "e3", user: "mia", at: "2026-12-29 21:00"),
                play("2", show: "salt", item: "e2", user: "mia", at: "2026-12-29 20:30"),
                play("1", show: "salt", item: "e2", user: "mia", at: "2026-12-29 20:00"),
            ]
            for (index, number) in [("2", "1"), ("1", "9"), ("1", "8"), ("1", "8")].enumerated() {
                plays[index].season = number.0
                plays[index].episode = number.1
            }
            #expect(PlexDashboardRun(plays: plays).subtitle == "S1 · E8, E9, S2 · E1")
            #expect(PlexDashboardRun(plays: [plays[0]]).subtitle == "e4")
        }

        @Test func `an older page extends the last run without changing its identity`() {
            let first = [play("2", show: "salt", item: "e2", user: "mia", at: "2026-12-29 20:40")]
            let second = first + [play("1", show: "salt", item: "e1", user: "mia", at: "2026-12-29 19:50")]
            let before = PlexDashboardHistoryDay.days(of: first, calendar: calendar)
            let after = PlexDashboardHistoryDay.days(of: second, calendar: calendar)
            #expect(before[0].runs.map(\.id) == after[0].runs.map(\.id))
            #expect(after[0].runs[0].plays.count == 2)
        }

        @Test func `a summary counts users, episodes and days`() {
            let summary = PlexDashboardPlaySummary([
                play("4", show: "salt", item: "e2", user: "mia", at: "2026-12-29 21:00"),
                play("3", show: "salt", item: "e1", user: "mia", at: "2026-12-29 20:00"),
                play("2", show: "salt", item: "e1", user: "jonas", at: "2026-12-28 20:00"),
            ], calendar: calendar, recentCount: 2)
            #expect(summary.plays == 3)
            #expect(summary.lastPlayed == date("2026-12-29 21:00"))
            #expect(summary.users.map(\.id) == ["mia", "jonas"])
            #expect(summary.items.map(\.count) == [2, 1])
            #expect(summary.items[0].id == "e1")
            #expect(summary.recent.map(\.id) == ["4", "3"])
            #expect(summary.playsPerDay == [date("2026-12-29 00:00"): 2, date("2026-12-28 00:00"): 1])
        }

        @Test func `daily buckets survive the change to summer time`() {
            let buckets = PlexDashboardBucket.buckets(
                of: [date("2026-03-29 00:00"): 2, date("2026-03-30 00:00"): 1],
                on: PlexDashboardBucket.scale(
                    from: date("2026-03-28 10:00"), through: date("2026-03-30 09:00"), unit: .day, calendar: calendar,
                ),
            )
            #expect(buckets.map(\.plays) == [0, 2, 1])
            #expect(buckets[1].end == date("2026-03-30 00:00"))
        }

        @Test func `weekly buckets end today and keep every play`() {
            let buckets = PlexDashboardBucket.buckets(
                of: [date("2026-10-01 00:00"): 4, date("2026-12-23 00:00"): 1, date("2026-12-29 00:00"): 2],
                on: PlexDashboardBucket.scale(
                    from: date("2026-10-01 00:00"), through: date("2026-12-29 21:00"), unit: .week, calendar: calendar,
                ),
            )
            #expect(buckets.count == 13)
            #expect(buckets.last?.plays == 3)
            #expect(buckets.first?.start == date("2026-10-01 00:00"))
            #expect(buckets.reduce(0) { $0 + $1.plays } == 7)
        }

        @Test func `monthly buckets follow the calendar`() {
            let buckets = PlexDashboardBucket.buckets(
                of: [date("2025-12-31 00:00"): 1, date("2026-01-01 00:00"): 5],
                on: PlexDashboardBucket.scale(
                    from: date("2025-12-20 00:00"), through: date("2026-02-10 00:00"), unit: .month, calendar: calendar,
                ),
            )
            #expect(buckets.map(\.plays) == [1, 5, 0])
            #expect(buckets.map(\.start) == [
                date("2025-12-20 00:00"),
                date("2026-01-01 00:00"),
                date("2026-02-01 00:00"),
            ])
        }

        /// A loaded page regroups the whole history on the main actor, and a selection sums up its title.
        @Test(arguments: [1, 30]) func `ten thousand plays are summed up quickly`(titles: Int) {
            let start = date("2026-12-29 21:00")
            let plays = (0 ..< 10000).map { index in
                play(
                    "\(index)",
                    show: "show\(index / 3 % titles)",
                    item: "e\(index % 400)",
                    user: "u\(index % 5)",
                    date: start.addingTimeInterval(Double(index) * -240),
                )
            }
            let duration = ContinuousClock().measure {
                let summary = PlexDashboardHistorySummary(plays, now: start, calendar: calendar)
                #expect(summary.bars.reduce(0) { $0 + $1.plays } == 10000)
                #expect(summary.title(plays[0].titleID).plays >= 10000 / titles)
                #expect(summary.days.flatMap(\.runs).compactMap(\.subtitle).isEmpty == false)
            }
            #expect(duration < .seconds(1), "took \(duration)")
        }

        @Test func `the bars of a title hold all of its plays in the time zone of the summary`() throws {
            var calendar = calendar
            calendar.timeZone = try #require(TimeZone(identifier: "Pacific/Auckland"))
            let summary = PlexDashboardHistorySummary([
                play("2", show: "salt", item: "e2", user: "mia", at: "2026-12-29 21:00"),
                play("1", show: "salt", item: "e1", user: "mia", at: "2026-10-01 08:00"),
            ], now: date("2026-12-29 22:00"), calendar: calendar)
            let title = summary.title("episode|salt")
            let bars = PlexDashboardBucket.buckets(of: title.playsPerDay, on: summary.titleScale)
            #expect(bars.reduce(0) { $0 + $1.plays } == 2)
            #expect(bars.last?.plays == 1)
        }

        @Test func `a reused session key is another stream`() {
            var first = play("7", show: "salt", item: "e1", user: "mia", at: "2026-12-29 21:00")
            let second = play("7", show: "orbit", item: "orbit", user: "jonas", at: "2026-12-29 21:00")
            #expect(first.streamID != second.streamID)
            first.season = "2"
            #expect(first.streamID == play("7", show: "salt", item: "e1", user: "mia", at: "2026-12-29 21:05").streamID)
        }

        private func date(_ text: String) -> Date {
            let formatter = DateFormatter()
            formatter.locale = Locale(identifier: "en_US_POSIX")
            formatter.timeZone = calendar.timeZone
            formatter.dateFormat = "yyyy-MM-dd HH:mm"
            return formatter.date(from: text)!
        }

        private func play(
            _ id: String, show: String, item: String, user: String?, at time: String,
            kind: PlexDashboardMediaKind = .episode,
        ) -> PlexDashboardPlay {
            play(id, show: show, item: item, user: user, date: date(time), kind: kind)
        }

        private func play(
            _ id: String, show: String, item: String, user: String?, date: Date,
            kind: PlexDashboardMediaKind = .episode,
        ) -> PlexDashboardPlay {
            PlexDashboardPlay(
                id: id, ratingKey: item, groupKey: show, title: show, subtitle: item, kind: kind, thumb: nil,
                accountID: user, userName: nil, userThumb: nil, viewedAt: date, player: nil, state: nil, decision: nil,
                progress: nil, sessionID: nil, streamDetails: [],
            )
        }
    }
#endif
