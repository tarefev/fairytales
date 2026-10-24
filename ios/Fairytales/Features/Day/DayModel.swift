import Diary
import Foundation
import Recognition
import Units

/// What the day screen shows, how it moves between days, and what happens to what a person sends.
@Observable
final class DayModel {
    private(set) var day: DiaryDay
    private(set) var summary: DaySummary?
    /// What the person sent and the app is still working on, or couldn't.
    private(set) var inputs: [DiaryInput] = []
    private(set) var failure: String?
    /// A passing line, such as food that landed on another day.
    private(set) var notice: String?

    /// Until goals are designed, the screen counts against a fixed number.
    let energyGoal: Double = 2000

    /// Photos picked but not sent yet.
    private(set) var attached: [PreparedPhoto] = []
    /// How many photos one input may carry, as the server allows.
    let maxPhotos = 5

    let calendar: DayCalendar
    let photos: PhotoStore
    private let database: DiaryDatabase
    private let client: RecognitionClient?
    private let draft: DiaryDraft
    private let units: UnitRegistry
    private let preferences: UnitPreferences
    private let formatter: QuantityFormatter
    private let converter: QuantityConverter

    init(
        database: DiaryDatabase,
        photos: PhotoStore,
        client: RecognitionClient?,
        locale: Locale = .current,
        timeZone: TimeZone = .current
    ) throws {
        self.database = database
        self.photos = photos
        self.client = client
        units = try UnitRegistry.bundled()
        preferences = UnitPreferences(locale: locale, registry: units)
        formatter = QuantityFormatter(registry: units, locale: locale)
        converter = QuantityConverter(registry: units)
        calendar = DayCalendar(timeZone: timeZone)
        draft = DiaryDraft(units: units, calendar: calendar, locale: locale)
        day = calendar.day(for: Date())
    }

    var isToday: Bool {
        day == calendar.day(for: Date())
    }

    var title: String {
        let today = calendar.day(for: Date())
        if day == today {
            return "Today"
        }
        if day == calendar.day(before: today) {
            return "Yesterday"
        }
        return calendar.start(of: day).formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated))
    }

    func load() async {
        do {
            summary = try await database.summary(of: day, calendar: calendar)
            inputs = try await database.inputs(on: day).filter(\.isOnScreen)
            failure = nil
        } catch {
            failure = error.localizedDescription
        }
    }

    func showDayBefore() async {
        day = calendar.day(before: day)
        notice = nil
        await load()
    }

    func showDayAfter() async {
        guard !isToday else { return }
        day = calendar.day(after: day)
        notice = nil
        await load()
    }

    // MARK: - Photos

    /// Shrinks the picked photo and keeps it until the person sends it.
    func attach(_ data: Data) {
        guard attached.count < maxPhotos, let prepared = PhotoPreparation.prepare(data) else { return }
        attached.append(prepared)
    }

    func removeAttachment(at index: Int) {
        guard attached.indices.contains(index) else { return }
        attached.remove(at: index)
    }

    // MARK: - Sending

    /// Saves what the person sent, shows it straight away, and asks the server to read it.
    func send(_ text: String) async {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let picked = attached
        attached = []
        guard !text.isEmpty || !picked.isEmpty else { return }

        var input = DiaryInput(day: day, text: text)
        input.photos = picked.compactMap { photo in
            guard let fileName = try? photos.save(photo.jpeg) else { return nil }
            return InputPhoto(inputID: input.id, fileName: fileName, takenAt: photo.takenAt)
        }
        do {
            try await database.save(input)
        } catch {
            failure = error.localizedDescription
            return
        }
        notice = nil
        await load()
        await recognize(input)
    }

    func retry(_ input: DiaryInput) async {
        var again = input
        again.state = .pending
        again.failure = nil
        try? await database.save(again)
        await load()
        await recognize(again)
    }

    func dismiss(_ input: DiaryInput) async {
        for photo in input.photos {
            photos.delete(photo.fileName)
        }
        try? await database.delete(input: input.id)
        await load()
    }

    func delete(_ entry: FoodEntry) async {
        do {
            try await database.delete(entry.id)
            await load()
        } catch {
            failure = error.localizedDescription
        }
    }

    private func recognize(_ input: DiaryInput) async {
        guard let client else {
            try? await database.fail(input, because: "This build has no server token")
            await load()
            return
        }
        do {
            let jpegs = input.photos.compactMap { photos.data(of: $0.fileName) }
            let answer = try await client.recognize(text: input.text, photos: jpegs, on: input.day)
            // A photo knows when it was taken, which beats the day on screen.
            let taken = input.photos.compactMap(\.takenAt).min()
            let entries = draft.entries(from: answer, now: Date(), openDay: input.day, photoTaken: taken)
            try await database.finish(input, with: entries, answer: answer.answer?.text)
            tellAboutOtherDays(entries)
        } catch {
            try? await database.fail(input, because: Self.message(for: error))
        }
        await load()
    }

    /// Food can land on another day when the person says "yesterday". There is no feed to
    /// notice it in, so say it out loud.
    private func tellAboutOtherDays(_ entries: [FoodEntry]) {
        let elsewhere = Set(entries.map { calendar.day(for: $0.time) }).subtracting([day])
        guard let other = elsewhere.sorted().last else { return }
        let today = calendar.day(for: Date())
        let name = if other == today {
            "today"
        } else if other == calendar.day(before: today) {
            "yesterday"
        } else {
            calendar.start(of: other).formatted(.dateTime.day().month(.abbreviated))
        }
        notice = "Added to \(name)"
    }

    private static func message(for error: any Error) -> String {
        switch error {
        case RecognitionError.offline:
            "No connection. Tap to try again."
        case RecognitionError.notAllowed, RecognitionError.notConfigured:
            "This app isn't allowed to use the server."
        case RecognitionError.tooOften:
            "Too many requests. Try again in a minute."
        case RecognitionError.unreadableAnswer:
            "The answer didn't make sense. Try again."
        default:
            "Couldn't reach the server. Tap to try again."
        }
    }

    // MARK: - Text

    /// An amount of energy in the unit the person prefers: "1,420 cal" in the US, "1,420 kcal" elsewhere.
    func energy(_ kilocalories: Double) -> String {
        text(for: Quantity(amount: kilocalories, unit: .kilocalorie), in: preferences.energy)
    }

    /// Grams of a nutrient: "82 g".
    func grams(_ amount: Double) -> String {
        (try? formatter.string(for: Quantity(amount: amount, unit: .gram))) ?? ""
    }

    /// What the entry says under its name: "1 bowl · 250 g · 8:12".
    func details(of entry: FoodEntry) -> String {
        var parts = [(try? formatter.string(for: entry.quantity)) ?? ""]
        if entry.quantity != entry.measured {
            let unit = units.unit(entry.measured.unit)?.kind == .volume ? preferences.liquid : preferences.foodWeight
            parts.append(text(for: entry.measured, in: unit))
        }
        if !entry.isTimeApproximate {
            parts.append(entry.time.formatted(date: .omitted, time: .shortened))
        }
        return parts.filter { !$0.isEmpty }.joined(separator: " · ")
    }

    private func text(for quantity: Quantity, in unit: UnitID) -> String {
        guard let converted = try? converter.convert(quantity, to: unit),
              let text = try? formatter.string(for: converted) else {
            return (try? formatter.string(for: quantity)) ?? ""
        }
        return text
    }
}
