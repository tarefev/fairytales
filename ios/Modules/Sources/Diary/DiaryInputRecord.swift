import Foundation
import GRDB

/// How an input sits in the database.
struct DiaryInputRecord: Codable, FetchableRecord, PersistableRecord {
    static let databaseTableName = "input"

    static func databaseUUIDEncodingStrategy(for column: String) -> DatabaseUUIDEncodingStrategy {
        .lowercaseString
    }

    var id: UUID
    var createdAt: Date
    /// The open day, as "2026-09-20": what the person was looking at can't be worked out later.
    var day: String
    var text: String
    var state: String
    var failure: String?
    var answer: String?
}

extension DiaryInputRecord {
    init(_ input: DiaryInput) {
        id = input.id
        createdAt = input.createdAt
        day = input.day.description
        text = input.text
        state = input.state.rawValue
        failure = input.failure
        answer = input.answer
    }

    func input(photos: [InputPhoto] = []) -> DiaryInput? {
        guard let day = DiaryDay(isoDate: day), let state = DiaryInput.State(rawValue: state) else {
            return nil
        }
        return DiaryInput(
            id: id,
            createdAt: createdAt,
            day: day,
            text: text,
            state: state,
            failure: failure,
            answer: answer,
            photos: photos
        )
    }
}
