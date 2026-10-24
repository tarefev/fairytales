import Foundation
import Testing
import Diary
import Recognition

/// A real answer from the server, kept as it came back.
let pancakesAndWine = """
{
  "answer": {
    "schema": 1,
    "kind": "food",
    "items": [
      {
        "type": "food", "name": "Pancakes with honey", "emoji": "🥞", "key": "pancakes/plain",
        "quantity": "3 pieces", "grams": 210, "milliliters": null,
        "per100": { "energy": 220, "protein": 6, "fat": 9, "carbs": 36, "fiber": null,
                    "water": null, "caffeine": null, "alcohol": null, "source": "est" },
        "portion": { "energy": 462, "protein": 12.6, "fat": 18.9, "carbs": 75.6, "fiber": null,
                     "water": 0, "caffeine": null, "alcohol": null },
        "dose": null,
        "when": { "relative": "last_night", "date": null, "time": null }
      },
      {
        "type": "food", "name": "Red wine", "emoji": "🍷", "key": "wine/red",
        "quantity": "1 glass", "grams": null, "milliliters": 150,
        "per100": { "energy": 85, "protein": 0.1, "fat": 0, "carbs": 2.6, "fiber": null,
                    "water": 0, "caffeine": null, "alcohol": 9.5, "source": "est" },
        "portion": { "energy": 127.5, "protein": 0.2, "fat": 0, "carbs": 3.9, "fiber": null,
                     "water": 0, "caffeine": null, "alcohol": 14.25 },
        "dose": null,
        "when": { "relative": "last_night", "date": null, "time": null }
      }
    ],
    "answer": null
  },
  "meta": { "model": "gpt-5.1-2025-11-13", "inputTokens": 2120, "outputTokens": 324, "ms": 2909 }
}
"""

struct RecognizedAnswerTests {
    @Test func aRealAnswerIsRead() throws {
        let answer = try decodeAnswer(pancakesAndWine)
        #expect(answer.kind == .food)
        #expect(answer.items.count == 2)

        let pancakes = try #require(answer.items.first)
        #expect(pancakes.kind == .food)
        #expect(pancakes.name == "Pancakes with honey")
        #expect(pancakes.emoji == "🥞")
        #expect(pancakes.key == "pancakes/plain")
        #expect(pancakes.quantity == "3 pieces")
        #expect(pancakes.grams == 210)
        #expect(pancakes.milliliters == nil)
        #expect(pancakes.portion?.energy == 462)
        #expect(pancakes.when.relative == .lastNight)

        let wine = try #require(answer.items.last)
        #expect(wine.milliliters == 150)
        #expect(wine.portion?.alcohol == 14.25)
    }

    @Test func itemsThisVersionDoesNotKnowAreSkipped() throws {
        let json = """
        { "schema": 1, "kind": "food", "answer": null, "items": [
            { "type": "workout", "name": "Running 5 km" },
            { "type": "food", "name": "Rice", "quantity": "1 bowl", "grams": 200,
              "when": { "relative": null, "date": null, "time": null } }
        ] }
        """
        let answer = try JSONDecoder().decode(RecognizedAnswer.self, from: Data(json.utf8))
        #expect(answer.items.map(\.name) == ["Rice"])
    }

    @Test func anUnknownKindMeansNothingToLog() throws {
        let json = #"{ "schema": 1, "kind": "workout_log", "items": [], "answer": null }"#
        #expect(try JSONDecoder().decode(RecognizedAnswer.self, from: Data(json.utf8)).kind == .nothing)
    }

    @Test func aQuestionCarriesItsAnswer() throws {
        let json = """
        { "schema": 1, "kind": "question", "items": [],
          "answer": { "text": "The label says 250 kcal per 100 g.", "confident": true } }
        """
        let answer = try JSONDecoder().decode(RecognizedAnswer.self, from: Data(json.utf8))
        #expect(answer.kind == .question)
        #expect(answer.answer?.text.hasPrefix("The label") == true)
        #expect(answer.answer?.confident == true)
    }
}

func decodeAnswer(_ json: String) throws -> RecognizedAnswer {
    struct Envelope: Decodable {
        var answer: RecognizedAnswer
    }
    return try JSONDecoder().decode(Envelope.self, from: Data(json.utf8)).answer
}
