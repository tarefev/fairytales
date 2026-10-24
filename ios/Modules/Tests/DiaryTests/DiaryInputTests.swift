import Foundation
import Testing
import Diary
import Units

struct DiaryInputTests {
    let database: DiaryDatabase
    let calendar: DayCalendar
    let day = DiaryDay(year: 2026, month: 9, day: 20)

    init() throws {
        database = try DiaryDatabase.inMemory()
        calendar = DayCalendar(timeZone: try #require(TimeZone(identifier: "Asia/Singapore")))
    }

    @Test func anInputWaitsUntilItIsFinished() async throws {
        let input = DiaryInput(day: day, text: "two slices of pizza")
        try await database.save(input)

        let waiting = try await database.inputs(on: day)
        #expect(waiting.map(\.id) == [input.id])
        #expect(waiting.first?.state == .pending)
        #expect(waiting.first?.isOnScreen == true)
    }

    @Test func finishingSavesTheFoodAndTheInputTogether() async throws {
        let input = DiaryInput(day: day, text: "two slices of pizza")
        try await database.save(input)

        let entry = FoodEntry(
            time: calendar.start(of: day).addingTimeInterval(8 * 3600),
            name: "Pepperoni pizza",
            quantity: Quantity(amount: 2, unit: "slice"),
            measured: Quantity(amount: 214, unit: .gram),
            nutrients: Nutrients(energy: 570)
        )
        try await database.finish(input, with: [entry])

        let entries = try await database.entries(on: day, calendar: calendar)
        #expect(entries.count == 1)
        // The food knows which input it came from.
        #expect(entries.first?.inputID == input.id)

        let finished = try #require(try await database.inputs(on: day).first)
        #expect(finished.state == .done)
        #expect(finished.isOnScreen == false)
    }

    @Test func aFailureKeepsTheTextAndSaysWhy() async throws {
        let input = DiaryInput(day: day, text: "two slices of pizza")
        try await database.save(input)
        try await database.fail(input, because: "No connection")

        let failed = try #require(try await database.inputs(on: day).first)
        #expect(failed.state == .failed)
        #expect(failed.failure == "No connection")
        #expect(failed.text == "two slices of pizza")
        #expect(failed.isOnScreen)
    }

    @Test func anAnswerToAQuestionStaysOnScreen() async throws {
        let input = DiaryInput(day: day, text: "how many calories in a banana?")
        try await database.save(input)
        try await database.finish(input, with: [], answer: "About 105 kcal for a medium one.")

        let answered = try #require(try await database.inputs(on: day).first)
        #expect(answered.state == .done)
        #expect(answered.answer == "About 105 kcal for a medium one.")
        #expect(answered.isOnScreen)
    }

    @Test func inputsBelongToTheDayTheyWereSentOn() async throws {
        try await database.save(DiaryInput(day: day, text: "today"))
        try await database.save(DiaryInput(day: calendar.day(before: day), text: "yesterday"))

        #expect(try await database.inputs(on: day).map(\.text) == ["today"])
        #expect(try await database.inputs(on: calendar.day(before: day)).map(\.text) == ["yesterday"])
    }

    @Test func anInputCanBeThrownAway() async throws {
        let input = DiaryInput(day: day, text: "rubbish")
        try await database.save(input)
        try await database.delete(input: input.id)
        #expect(try await database.inputs(on: day).isEmpty)
    }
}
