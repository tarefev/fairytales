import Foundation
import GRDB

/// How a photo of an input sits in the database. The picture itself is a file on disk:
/// databases are for numbers and text, not for megabytes.
struct InputPhotoRecord: Codable, FetchableRecord, PersistableRecord {
    static let databaseTableName = "inputPhoto"

    static func databaseUUIDEncodingStrategy(for column: String) -> DatabaseUUIDEncodingStrategy {
        .lowercaseString
    }

    var id: UUID
    var inputId: UUID
    var fileName: String
    var takenAt: Date?
    var createdAt: Date
}

extension InputPhotoRecord {
    init(_ photo: InputPhoto) {
        id = photo.id
        inputId = photo.inputID
        fileName = photo.fileName
        takenAt = photo.takenAt
        createdAt = photo.createdAt
    }

    var photo: InputPhoto {
        InputPhoto(id: id, inputID: inputId, fileName: fileName, takenAt: takenAt, createdAt: createdAt)
    }
}
