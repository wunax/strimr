import Foundation

/// A day without a time or a time zone, such as a birth date: it reads the same wherever the device is.
nonisolated struct CalendarDay: Hashable, Codable, Sendable {
    let year: Int
    let month: Int
    let day: Int

    private static let gregorian: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        return calendar
    }()

    /// Nil when the calendar has no such day.
    init?(year: Int, month: Int, day: Int) {
        let components = DateComponents(calendar: Self.gregorian, year: year, month: month, day: day)
        guard components.isValidDate else { return nil }
        self.year = year
        self.month = month
        self.day = day
    }

    /// Reads the day of `yyyy-MM-dd`, with or without a time behind it.
    init?(iso8601 value: String) {
        let parts = value.prefix(10).split(separator: "-", omittingEmptySubsequences: false)
        guard parts.count == 3, parts[0].count == 4, parts[1].count == 2, parts[2].count == 2,
              let year = Int(parts[0]), let month = Int(parts[1]), let day = Int(parts[2])
        else { return nil }
        self.init(year: year, month: month, day: day)
    }

    /// The day it is at `date` in `timeZone`.
    init(date: Date, timeZone: TimeZone = .current) {
        var calendar = Self.gregorian
        calendar.timeZone = timeZone
        let components = calendar.dateComponents([.year, .month, .day], from: date)
        year = components.year ?? 1
        month = components.month ?? 1
        day = components.day ?? 1
    }

    /// Full years from this day to `end`, nil when `end` comes first. Someone born on February 29 turns a year older
    /// on March 1 of the other years.
    func fullYears(until end: CalendarDay) -> Int? {
        let hadAnniversary = (end.month, end.day) >= (month, day)
        let years = end.year - year - (hadAnniversary ? 0 : 1)
        return years >= 0 ? years : nil
    }

    /// The day written out in the user's language and calendar.
    func formatted() -> String {
        let components = DateComponents(year: year, month: month, day: day)
        guard let date = Self.gregorian.date(from: components) else { return "" }
        return date.formatted(Date.FormatStyle(date: .long, time: .omitted, timeZone: .gmt))
    }
}
