import Foundation
import Testing
import Diary

struct DayCalendarTests {
    let singapore: TimeZone
    let newYork: TimeZone

    init() throws {
        singapore = try #require(TimeZone(identifier: "Asia/Singapore"))
        newYork = try #require(TimeZone(identifier: "America/New_York"))
    }

    @Test func nightBelongsToTheDayBefore() throws {
        let calendar = DayCalendar(timeZone: singapore)
        #expect(calendar.day(for: try date(2026, 9, 20, 0, 30, in: singapore)) == DiaryDay(year: 2026, month: 9, day: 19))
        #expect(calendar.day(for: try date(2026, 9, 20, 4, 59, in: singapore)) == DiaryDay(year: 2026, month: 9, day: 19))
        #expect(calendar.day(for: try date(2026, 9, 20, 5, 0, in: singapore)) == DiaryDay(year: 2026, month: 9, day: 20))
        #expect(calendar.day(for: try date(2026, 9, 20, 23, 59, in: singapore)) == DiaryDay(year: 2026, month: 9, day: 20))
    }

    @Test func aDayRunsFromBoundaryToBoundary() throws {
        let calendar = DayCalendar(timeZone: singapore)
        let range = calendar.range(of: DiaryDay(year: 2026, month: 9, day: 20))
        #expect(range.lowerBound == (try date(2026, 9, 20, 5, 0, in: singapore)))
        #expect(range.upperBound == (try date(2026, 9, 21, 5, 0, in: singapore)))
    }

    @Test func midnightBoundaryIsPossible() throws {
        let calendar = DayCalendar(timeZone: singapore, boundaryHour: 0)
        #expect(calendar.day(for: try date(2026, 9, 20, 0, 30, in: singapore)) == DiaryDay(year: 2026, month: 9, day: 20))
    }

    @Test func daysMoveAcrossMonthsAndYears() {
        let calendar = DayCalendar(timeZone: singapore)
        #expect(calendar.day(after: DiaryDay(year: 2026, month: 12, day: 31)) == DiaryDay(year: 2027, month: 1, day: 1))
        #expect(calendar.day(before: DiaryDay(year: 2027, month: 1, day: 1)) == DiaryDay(year: 2026, month: 12, day: 31))
        // 2028 is a leap year.
        #expect(calendar.day(before: DiaryDay(year: 2028, month: 3, day: 1)) == DiaryDay(year: 2028, month: 2, day: 29))
    }

    @Test func clockChangesShortenAndLengthenTheDay() throws {
        let calendar = DayCalendar(timeZone: newYork)
        // Clocks go forward at 02:00 on 8 March 2026 and back at 02:00 on 1 November 2026,
        // both in the night that belongs to the day before.
        let springForward = calendar.range(of: DiaryDay(year: 2026, month: 3, day: 7))
        #expect(springForward.upperBound.timeIntervalSince(springForward.lowerBound) == 23 * 3600)
        let fallBack = calendar.range(of: DiaryDay(year: 2026, month: 10, day: 31))
        #expect(fallBack.upperBound.timeIntervalSince(fallBack.lowerBound) == 25 * 3600)
        // Half past three that night is still the seventh, and the eighth is a whole day again.
        #expect(calendar.day(for: try date(2026, 3, 8, 3, 30, in: newYork)) == DiaryDay(year: 2026, month: 3, day: 7))
        let afterTheChange = calendar.range(of: DiaryDay(year: 2026, month: 3, day: 8))
        #expect(afterTheChange.upperBound.timeIntervalSince(afterTheChange.lowerBound) == 24 * 3600)
    }

    @Test func theTimeZoneDecidesTheDay() throws {
        // The same moment: 05:00 in Singapore, still 17:00 of the day before in New York.
        let moment = try date(2026, 9, 21, 5, 0, in: singapore)
        #expect(DayCalendar(timeZone: singapore).day(for: moment) == DiaryDay(year: 2026, month: 9, day: 21))
        #expect(DayCalendar(timeZone: newYork).day(for: moment) == DiaryDay(year: 2026, month: 9, day: 20))
    }

    @Test func daysSortAndPrintByDate() {
        #expect(DiaryDay(year: 2026, month: 9, day: 9) < DiaryDay(year: 2026, month: 9, day: 10))
        #expect(DiaryDay(year: 2026, month: 9, day: 30) < DiaryDay(year: 2026, month: 10, day: 1))
        #expect("\(DiaryDay(year: 2026, month: 9, day: 9))" == "2026-09-09")
    }
}

private func date(_ year: Int, _ month: Int, _ day: Int, _ hour: Int, _ minute: Int, in timeZone: TimeZone) throws -> Date {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = timeZone
    let components = DateComponents(year: year, month: month, day: day, hour: hour, minute: minute)
    return try #require(calendar.date(from: components))
}
