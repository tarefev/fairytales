import Foundation

/// When a record actually happened, once everything is taken into account.
public struct ResolvedTime: Hashable, Sendable {
    public var time: Date
    /// The time was worked out rather than known, so the screen shows no clock.
    public var isApproximate: Bool
    public var day: DiaryDay
}

/// Works out when a record belongs, from four sources, strongest first:
/// what the person said, the moment a photo was taken, the day open on screen, and now.
public struct TimeResolver: Sendable {
    public let calendar: DayCalendar

    /// Where a record goes when nothing says otherwise and the day is over: the middle of the day.
    static let neutralHour = 12
    /// What "this morning" means when no clock time was given.
    static let morningHour = 9
    /// What "last night" means when no clock time was given.
    static let eveningHour = 21

    public init(calendar: DayCalendar) {
        self.calendar = calendar
    }

    /// - Parameters:
    ///   - spoken: what the AI heard about the time.
    ///   - openDay: the day the person is looking at.
    ///   - photoTaken: when the photo was taken, if the record came with one.
    public func resolve(
        _ spoken: SpokenTime,
        now: Date = Date(),
        openDay: DiaryDay,
        photoTaken: Date? = nil
    ) -> ResolvedTime {
        let today = calendar.day(for: now)
        let day = day(from: spoken, today: today, openDay: openDay, photoTaken: photoTaken)

        // The clock the person named wins over everything else.
        if let time = spoken.time {
            return ResolvedTime(time: calendar.date(of: time, on: day), isApproximate: false, day: day)
        }
        // A photo knows when it was taken, as long as it belongs to this day.
        if let photoTaken, calendar.day(for: photoTaken) == day {
            return ResolvedTime(time: photoTaken, isApproximate: false, day: day)
        }
        // Today is happening now, unless the person pointed at a part of the day that has passed.
        if day == today, spoken.relative != .lastNight, spoken.relative != .thisMorning {
            return ResolvedTime(time: now, isApproximate: false, day: day)
        }
        // A part of the day, or a day that is over, gets a plausible hour and no clock.
        let hour = switch spoken.relative {
        case .lastNight: Self.eveningHour
        case .thisMorning: Self.morningHour
        default: Self.neutralHour
        }
        let time = TimeOfDay(hour: hour, minute: 0).map { calendar.date(of: $0, on: day) } ?? calendar.start(of: day)
        return ResolvedTime(time: time, isApproximate: true, day: day)
    }

    private func day(from spoken: SpokenTime, today: DiaryDay, openDay: DiaryDay, photoTaken: Date?) -> DiaryDay {
        if let date = spoken.date {
            return date
        }
        // Words like "yesterday" are counted from the person's today, not from the day on screen:
        // people speak from where they stand, not from what they are looking at.
        switch spoken.relative {
        case .today, .thisMorning:
            return today
        case .yesterday, .lastNight:
            return calendar.day(before: today)
        case .dayBeforeYesterday:
            return calendar.day(before: calendar.day(before: today))
        case nil:
            break
        }
        if let photoTaken {
            return calendar.day(for: photoTaken)
        }
        return openDay
    }
}
