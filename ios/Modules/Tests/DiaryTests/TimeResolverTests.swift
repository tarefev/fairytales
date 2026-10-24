import Foundation
import Testing
import Diary

struct TimeResolverTests {
    let calendar: DayCalendar
    let resolver: TimeResolver
    /// Sunday 20 September 2026, 21:14 in Singapore.
    let now: Date
    let today = DiaryDay(year: 2026, month: 9, day: 20)
    let yesterday = DiaryDay(year: 2026, month: 9, day: 19)

    init() throws {
        calendar = DayCalendar(timeZone: try #require(TimeZone(identifier: "Asia/Singapore")))
        resolver = TimeResolver(calendar: calendar)
        now = calendar.date(of: try #require(TimeOfDay(hour: 21, minute: 14)), on: today)
    }

    @Test func aNamedDateAndTimeAreTakenAsTheyAre() throws {
        let spoken = SpokenTime(date: DiaryDay(year: 2026, month: 9, day: 12), time: TimeOfDay(hour: 20, minute: 30))
        let resolved = resolver.resolve(spoken, now: now, openDay: today)
        #expect(resolved.day == DiaryDay(year: 2026, month: 9, day: 12))
        #expect(resolved.isApproximate == false)
        #expect(resolved.time == calendar.date(of: try #require(TimeOfDay(hour: 20, minute: 30)), on: resolved.day))
    }

    @Test func nightHoursBelongToTheDayThatIsEnding() throws {
        let spoken = SpokenTime(relative: .yesterday, time: TimeOfDay(hour: 1, minute: 0))
        let resolved = resolver.resolve(spoken, now: now, openDay: today)
        #expect(resolved.day == yesterday)
        #expect(calendar.range(of: yesterday).contains(resolved.time))
        // One in the morning of the 19th is half past midnight of the 20th by the calendar.
        #expect(calendar.day(for: resolved.time) == yesterday)
    }

    @Test func todayWithNothingSaidIsNow() {
        let resolved = resolver.resolve(.unspoken, now: now, openDay: today)
        #expect(resolved.day == today)
        #expect(resolved.time == now)
        #expect(resolved.isApproximate == false)
    }

    @Test func aDayThatIsOverGetsAPlausibleHourAndNoClock() {
        let resolved = resolver.resolve(.unspoken, now: now, openDay: yesterday)
        #expect(resolved.day == yesterday)
        #expect(resolved.isApproximate)
        #expect(calendar.range(of: yesterday).contains(resolved.time))
    }

    @Test func lastNightIsYesterdayEvening() throws {
        let resolved = resolver.resolve(SpokenTime(relative: .lastNight), now: now, openDay: today)
        #expect(resolved.day == yesterday)
        #expect(resolved.isApproximate)
        #expect(resolved.time == calendar.date(of: try #require(TimeOfDay(hour: 21, minute: 0)), on: yesterday))
    }

    @Test func thisMorningIsTodayWithoutAClock() throws {
        let resolved = resolver.resolve(SpokenTime(relative: .thisMorning), now: now, openDay: today)
        #expect(resolved.day == today)
        #expect(resolved.isApproximate)
        #expect(resolved.time == calendar.date(of: try #require(TimeOfDay(hour: 9, minute: 0)), on: today))
    }

    @Test func aNamedClockTimeBeatsThePartOfTheDay() throws {
        let spoken = SpokenTime(relative: .thisMorning, time: TimeOfDay(hour: 7, minute: 40))
        let resolved = resolver.resolve(spoken, now: now, openDay: today)
        #expect(resolved.isApproximate == false)
        #expect(resolved.time == calendar.date(of: try #require(TimeOfDay(hour: 7, minute: 40)), on: today))
    }

    @Test func thePhotoDecidesTheDayWhenNothingIsSaid() throws {
        let taken = calendar.date(of: try #require(TimeOfDay(hour: 20, minute: 14)), on: yesterday)
        let resolved = resolver.resolve(.unspoken, now: now, openDay: today, photoTaken: taken)
        #expect(resolved.day == yesterday)
        #expect(resolved.time == taken)
        #expect(resolved.isApproximate == false)
    }

    @Test func wordsBeatThePhoto() throws {
        let taken = calendar.date(of: try #require(TimeOfDay(hour: 20, minute: 14)), on: today)
        let resolved = resolver.resolve(SpokenTime(relative: .yesterday), now: now, openDay: today, photoTaken: taken)
        #expect(resolved.day == yesterday)
        // The photo is from another day, so its time says nothing about this one.
        #expect(resolved.isApproximate)
    }

    @Test func theDayBeforeYesterdayCountsFromToday() {
        let resolved = resolver.resolve(SpokenTime(relative: .dayBeforeYesterday), now: now, openDay: today)
        #expect(resolved.day == DiaryDay(year: 2026, month: 9, day: 18))
    }

    @Test(arguments: [
        SpokenTime.unspoken,
        SpokenTime(relative: .lastNight),
        SpokenTime(relative: .yesterday, time: TimeOfDay(hour: 0, minute: 30)),
        SpokenTime(relative: .today, time: TimeOfDay(hour: 4, minute: 59)),
        SpokenTime(date: DiaryDay(year: 2026, month: 3, day: 7), time: TimeOfDay(hour: 23, minute: 59)),
    ])
    func aRecordAlwaysLandsInsideItsOwnDay(spoken: SpokenTime) {
        for openDay in [today, yesterday, DiaryDay(year: 2026, month: 1, day: 1)] {
            let resolved = resolver.resolve(spoken, now: now, openDay: openDay)
            #expect(calendar.range(of: resolved.day).contains(resolved.time), "\(spoken) on \(openDay)")
            #expect(calendar.day(for: resolved.time) == resolved.day, "\(spoken) on \(openDay)")
        }
    }

    @Test func whatTheModelSaidIsReadLeniently() throws {
        let json = #"{"relative": "yesterday", "date": "2026-09-12", "time": "20:30"}"#
        let spoken = try JSONDecoder().decode(SpokenTime.self, from: Data(json.utf8))
        #expect(spoken.relative == .yesterday)
        #expect(spoken.date == DiaryDay(year: 2026, month: 9, day: 12))
        #expect(spoken.time == TimeOfDay(hour: 20, minute: 30))

        // Values a newer model might send, or plain nonsense, count as unsaid.
        let odd = #"{"relative": "next_tuesday", "date": "12 September", "time": "25:00"}"#
        #expect(try JSONDecoder().decode(SpokenTime.self, from: Data(odd.utf8)) == .unspoken)
        #expect(try JSONDecoder().decode(SpokenTime.self, from: Data("{}".utf8)) == .unspoken)
    }
}
