import Foundation
import Testing
import Diary
import Units

struct DiaryDatabaseTests {
    let database: DiaryDatabase
    let calendar: DayCalendar
    let day = DiaryDay(year: 2026, month: 9, day: 20)

    init() throws {
        database = try DiaryDatabase.inMemory()
        calendar = DayCalendar(timeZone: try #require(TimeZone(identifier: "Asia/Singapore")))
    }

    @Test func entriesSurviveARoundTrip() async throws {
        let entry = FoodEntry(
            time: calendar.start(of: day).addingTimeInterval(3 * 3600),
            name: "Oatmeal with banana",
            emoji: "🥣",
            quantity: Quantity(amount: 1, unit: "bowl"),
            measured: Quantity(amount: 250, unit: .gram),
            nutrients: Nutrients(energy: 320, protein: 9, fat: 6, carbs: 58, fiber: 5, water: 120),
            createdAt: Date(timeIntervalSince1970: 1_780_000_000),
            updatedAt: Date(timeIntervalSince1970: 1_780_000_000)
        )
        try await database.save(entry)
        #expect(try await database.entries(on: day, calendar: calendar) == [entry])
    }

    @Test func entriesLandOnTheDayTheyBelongTo() async throws {
        let supper = try await saved(hoursAfterStart: 19.5) // 00:30 the next night
        let breakfast = try await saved(hoursAfterStart: 3)
        let nextMorning = try await saved(hoursAfterStart: 25)

        let today = try await database.entries(on: day, calendar: calendar)
        #expect(today.map(\.id) == [breakfast.id, supper.id])
        let tomorrow = try await database.entries(on: calendar.day(after: day), calendar: calendar)
        #expect(tomorrow.map(\.id) == [nextMorning.id])
    }

    @Test func savingTwiceUpdatesTheSameEntry() async throws {
        var entry = try await saved(hoursAfterStart: 5)
        entry.name = "Chicken breast, grilled"
        entry.nutrients.energy = 250
        try await database.save(entry)

        let entries = try await database.entries(on: day, calendar: calendar)
        #expect(entries.count == 1)
        #expect(entries.first?.name == "Chicken breast, grilled")
        #expect(entries.first?.nutrients.energy == 250)
    }

    @Test func deletingRemovesTheEntry() async throws {
        let entry = try await saved(hoursAfterStart: 5)
        try await database.delete(entry.id)
        #expect(try await database.entries(on: day, calendar: calendar).isEmpty)
    }

    @Test func theDayAddsUpWhatWasEaten() async throws {
        _ = try await saved(hoursAfterStart: 3, nutrients: Nutrients(energy: 320, protein: 9))
        _ = try await saved(hoursAfterStart: 8, nutrients: Nutrients(protein: 31))

        let summary = try await database.summary(of: day, calendar: calendar)
        #expect(summary.day == day)
        #expect(summary.entries.count == 2)
        // A missing number counts as zero.
        #expect(summary.totals.energy == 320)
        #expect(summary.totals.protein == 40)
        #expect(summary.totals.caffeine == 0)
    }

    @Test func aFileKeepsEntriesBetweenSessions() async throws {
        // A folder with a space in its name, like "Application Support" on the phone.
        let folder = FileManager.default.temporaryDirectory.appending(path: "Diary Tests \(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appending(path: "fairytales.sqlite")

        let entry = FoodEntry(
            time: calendar.start(of: day),
            name: "Espresso",
            quantity: Quantity(amount: 1, unit: "shot"),
            measured: Quantity(amount: 30, unit: .milliliter),
            nutrients: Nutrients(energy: 2, caffeine: 63)
        )
        try await DiaryDatabase(at: url).save(entry)

        let reopened = try DiaryDatabase(at: url)
        #expect(try await reopened.entries(on: day, calendar: calendar).map(\.id) == [entry.id])
    }

    @discardableResult
    private func saved(hoursAfterStart hours: Double, nutrients: Nutrients = Nutrients(energy: 100)) async throws -> FoodEntry {
        let entry = FoodEntry(
            time: calendar.start(of: day).addingTimeInterval(hours * 3600),
            name: "Food",
            quantity: Quantity(amount: 1, unit: "serving"),
            measured: Quantity(amount: 100, unit: .gram),
            nutrients: nutrients
        )
        try await database.save(entry)
        return entry
    }
}
