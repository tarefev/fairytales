import Foundation

/// A time of day on the clock, without a date.
public struct TimeOfDay: Hashable, Sendable, CustomStringConvertible {
    public let hour: Int
    public let minute: Int

    /// `nil` for anything that isn't a real time.
    public init?(hour: Int, minute: Int) {
        guard (0 ... 23).contains(hour), (0 ... 59).contains(minute) else { return nil }
        self.hour = hour
        self.minute = minute
    }

    /// Reads "20:30"; `nil` for anything else.
    public init?(_ text: String) {
        let parts = text.split(separator: ":", omittingEmptySubsequences: false)
        guard parts.count == 2, let hour = Int(parts[0]), let minute = Int(parts[1]) else { return nil }
        self.init(hour: hour, minute: minute)
    }

    public var description: String {
        String(format: "%02d:%02d", hour, minute)
    }
}

/// What the AI heard about when something happened. It never works out dates itself:
/// the day and the time follow from this, the day boundary and what the screen was showing.
public struct SpokenTime: Hashable, Sendable {
    /// A day named in words, counted from the person's today.
    public enum Relative: String, Sendable {
        case today
        case yesterday
        case dayBeforeYesterday = "day_before_yesterday"
        /// Earlier today, before the day got going.
        case thisMorning = "this_morning"
        /// The evening that has already passed: said in the morning, it means yesterday evening.
        case lastNight = "last_night"
    }

    public var relative: Relative?
    /// A date the person named outright.
    public var date: DiaryDay?
    public var time: TimeOfDay?

    public init(relative: Relative? = nil, date: DiaryDay? = nil, time: TimeOfDay? = nil) {
        self.relative = relative
        self.date = date
        self.time = time
    }

    /// Nothing was said about when.
    public static let unspoken = SpokenTime()

    public var isUnspoken: Bool {
        self == .unspoken
    }
}

// Read from the model's answer: {"relative": "yesterday", "date": "2026-09-12", "time": "20:30"}.
// A value this version can't read counts as unsaid rather than failing the whole answer.
extension SpokenTime: Codable {
    private enum CodingKeys: String, CodingKey {
        case relative, date, time
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        relative = (try? container.decodeIfPresent(String.self, forKey: .relative)).flatMap { $0.flatMap(Relative.init(rawValue:)) }
        date = (try? container.decodeIfPresent(String.self, forKey: .date)).flatMap { $0.flatMap(DiaryDay.init(isoDate:)) }
        time = (try? container.decodeIfPresent(String.self, forKey: .time)).flatMap { $0.flatMap(TimeOfDay.init) }
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encodeIfPresent(relative?.rawValue, forKey: .relative)
        try container.encodeIfPresent(date?.description, forKey: .date)
        try container.encodeIfPresent(time?.description, forKey: .time)
    }
}

extension DiaryDay {
    /// Reads "2026-09-12"; `nil` for anything else.
    public init?(isoDate text: String) {
        let parts = text.split(separator: "-", omittingEmptySubsequences: false)
        guard parts.count == 3, parts[0].count == 4, parts[1].count == 2, parts[2].count == 2,
              let year = Int(parts[0]), let month = Int(parts[1]), let day = Int(parts[2]),
              (1 ... 12).contains(month), (1 ... 31).contains(day) else {
            return nil
        }
        self.init(year: year, month: month, day: day)
    }
}
