import Foundation

/// Works out which diary day a moment belongs to.
///
/// The day runs from the boundary hour to the boundary hour in the person's time zone,
/// so supper at 00:30 still belongs to the day before.
public struct DayCalendar: Hashable, Sendable {
    public var timeZone: TimeZone
    /// The hour a diary day starts, 5 by default: people eat after midnight, and even
    /// those who leave for work very early rarely get up before 5:30.
    public var boundaryHour: Int

    public init(timeZone: TimeZone = .current, boundaryHour: Int = 5) {
        self.timeZone = timeZone
        self.boundaryHour = boundaryHour
    }

    public func day(for date: Date) -> DiaryDay {
        let calendar = calendar
        let day = DiaryDay(
            year: calendar.component(.year, from: date),
            month: calendar.component(.month, from: date),
            day: calendar.component(.day, from: date)
        )
        return calendar.component(.hour, from: date) < boundaryHour ? self.day(before: day) : day
    }

    /// The moment the day begins.
    public func start(of day: DiaryDay) -> Date {
        let components = DateComponents(
            timeZone: timeZone,
            year: day.year,
            month: day.month,
            day: day.day,
            hour: boundaryHour
        )
        // A day always has a first moment; the fallback only guards against a broken date.
        return calendar.date(from: components) ?? Date(timeIntervalSince1970: 0)
    }

    /// Everything recorded from the first moment of the day up to, but not including, the next one.
    public func range(of day: DiaryDay) -> Range<Date> {
        start(of: day) ..< start(of: self.day(after: day))
    }

    /// A time on the clock turned into a moment inside that diary day.
    /// Hours before the boundary belong to the night at its end: 01:00 of the 19th
    /// is half past midnight of the 20th by the calendar.
    public func date(of time: TimeOfDay, on day: DiaryDay) -> Date {
        let calendarDate = time.hour < boundaryHour ? self.day(after: day) : day
        let components = DateComponents(
            timeZone: timeZone,
            year: calendarDate.year,
            month: calendarDate.month,
            day: calendarDate.day,
            hour: time.hour,
            minute: time.minute
        )
        return calendar.date(from: components) ?? start(of: day)
    }

    public func day(after day: DiaryDay) -> DiaryDay {
        shift(day, by: 1)
    }

    public func day(before day: DiaryDay) -> DiaryDay {
        shift(day, by: -1)
    }

    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        return calendar
    }

    private func shift(_ day: DiaryDay, by days: Int) -> DiaryDay {
        let calendar = calendar
        // From midday, so that a clock change during the night can't land on another date.
        let components = DateComponents(timeZone: timeZone, year: day.year, month: day.month, day: day.day, hour: 12)
        guard let midday = calendar.date(from: components),
              let shifted = calendar.date(byAdding: .day, value: days, to: midday) else {
            return day
        }
        return DiaryDay(
            year: calendar.component(.year, from: shifted),
            month: calendar.component(.month, from: shifted),
            day: calendar.component(.day, from: shifted)
        )
    }
}
