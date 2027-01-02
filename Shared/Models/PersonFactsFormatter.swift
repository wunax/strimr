import Foundation

/// The lines under a person's name: role and age, then birth and death.
enum PersonFactsFormatter {
    /// Role and age. A dead person's age stands with the date of death instead.
    static func summary(for details: PersonDetails, today: CalendarDay = CalendarDay(date: .now)) -> [String] {
        var facts = [details.role?.title].compactMap(\.self)
        if details.deathDate == nil, let age = details.age(on: today) {
            facts.append(String(localized: "person.detail.age \(age)"))
        }
        return facts
    }

    static func birth(for details: PersonDetails) -> String? {
        switch (details.birthDate?.formatted(), details.birthPlace) {
        case let (date?, place?): String(localized: "person.detail.born.dateAndPlace \(date) \(place)")
        case let (date?, nil): String(localized: "person.detail.born.date \(date)")
        case let (nil, place?): String(localized: "person.detail.born.place \(place)")
        case (nil, nil): nil
        }
    }

    static func death(for details: PersonDetails) -> String? {
        guard let deathDate = details.deathDate else { return nil }
        let date = deathDate.formatted()
        guard let age = details.age(on: deathDate) else {
            return String(localized: "person.detail.died.date \(date)")
        }
        return String(localized: "person.detail.died.dateAndAge \(date) \(age)")
    }

    /// Everything on one line, where the page is wide enough: role, birth, then the age or the death.
    static func line(for details: PersonDetails, today: CalendarDay = CalendarDay(date: .now)) -> String {
        var facts = summary(for: details, today: today)
        let afterRole = details.role == nil ? 0 : 1
        facts.insert(contentsOf: [birth(for: details), death(for: details)].compactMap(\.self), at: afterRole)
        return facts.joined(separator: " · ")
    }
}
