import Foundation
import Testing
import Diary
import Recognition
import Units

struct DiaryDraftTests {
    let draft: DiaryDraft
    let calendar: DayCalendar
    let now: Date
    let today = DiaryDay(year: 2026, month: 9, day: 20)
    let yesterday = DiaryDay(year: 2026, month: 9, day: 19)

    init() throws {
        calendar = DayCalendar(timeZone: try #require(TimeZone(identifier: "Asia/Singapore")))
        draft = DiaryDraft(units: try UnitRegistry.bundled(), calendar: calendar, locale: Locale(identifier: "en_US"))
        now = calendar.date(of: try #require(TimeOfDay(hour: 21, minute: 14)), on: today)
    }

    @Test func aRealAnswerBecomesDiaryEntries() throws {
        let entries = draft.entries(from: try decodeAnswer(pancakesAndWine), now: now, openDay: today)
        #expect(entries.count == 2)

        let pancakes = try #require(entries.first)
        #expect(pancakes.name == "Pancakes with honey")
        #expect(pancakes.emoji == "🥞")
        // "3 pieces" is read by the units module; the weight stays as the model measured it.
        #expect(pancakes.quantity == Quantity(amount: 3, unit: "piece"))
        #expect(pancakes.measured == Quantity(amount: 210, unit: .gram))
        #expect(pancakes.nutrients.energy == 462)
        #expect(pancakes.nutrients.protein == 12.6)
        // "last night" lands on yesterday evening, without a clock.
        #expect(calendar.day(for: pancakes.time) == yesterday)
        #expect(pancakes.isTimeApproximate)

        let wine = try #require(entries.last)
        #expect(wine.quantity == Quantity(amount: 1, unit: "glass"))
        #expect(wine.measured == Quantity(amount: 150, unit: .milliliter))
        #expect(wine.nutrients.alcohol == 14.25)
    }

    @Test func wordsWeCannotReadLeaveTheWeightInCharge() throws {
        let answer = try answerWith(#""quantity": "a decent helping", "grams": 180"#)
        let entry = try #require(draft.entries(from: answer, now: now, openDay: today).first)
        #expect(entry.quantity == Quantity(amount: 180, unit: .gram))
        #expect(entry.measured == Quantity(amount: 180, unit: .gram))
    }

    @Test func anItemWithoutAWeightIsLeftOut() throws {
        let answer = try answerWith(#""quantity": "1 bowl", "grams": null"#)
        #expect(draft.entries(from: answer, now: now, openDay: today).isEmpty)
    }

    @Test func supplementsAreNotFoodYet() throws {
        let json = """
        { "schema": 1, "kind": "food", "answer": null, "items": [
            { "type": "med", "name": "Vitamin D", "emoji": "💊", "dose": "2000 IU",
              "when": { "relative": null, "date": null, "time": null } }
        ] }
        """
        let answer = try JSONDecoder().decode(RecognizedAnswer.self, from: Data(json.utf8))
        #expect(draft.entries(from: answer, now: now, openDay: today).isEmpty)
    }

    @Test func nothingSaidAboutTimePutsTheFoodOnTheOpenDay() throws {
        let answer = try answerWith(#""quantity": "250 g", "grams": 250"#)
        let entry = try #require(draft.entries(from: answer, now: now, openDay: yesterday).first)
        #expect(calendar.day(for: entry.time) == yesterday)
        #expect(entry.isTimeApproximate)
    }

    private func answerWith(_ fields: String) throws -> RecognizedAnswer {
        let json = """
        { "schema": 1, "kind": "food", "answer": null, "items": [
            { "type": "food", "name": "Rice", \(fields),
              "portion": { "energy": 234, "protein": 4.4, "fat": 0.5, "carbs": 52 },
              "when": { "relative": null, "date": null, "time": null } }
        ] }
        """
        return try JSONDecoder().decode(RecognizedAnswer.self, from: Data(json.utf8))
    }
}
