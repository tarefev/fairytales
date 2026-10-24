import Foundation
import GRDB

/// The app's own SQLite database, reached only through this type.
///
/// Every module owns its tables and its migrations; so far there is only the diary.
/// Changes to the schema are made by adding, never by rewriting what is already there.
public struct DiaryDatabase: Sendable {
    private let writer: any DatabaseWriter

    /// Opens the database file, creating the file and its tables when they are missing.
    public init(at url: URL) throws {
        // Plain file path: SQLite doesn't understand percent-encoded spaces.
        let queue = try DatabaseQueue(path: url.path(percentEncoded: false))
        try Self.migrator.migrate(queue)
        writer = queue
    }

    /// A database that lives only as long as the run: for tests and previews.
    public static func inMemory() throws -> DiaryDatabase {
        let queue = try DatabaseQueue()
        try migrator.migrate(queue)
        return DiaryDatabase(writer: queue)
    }

    private init(writer: any DatabaseWriter) {
        self.writer = writer
    }

    /// Adds the entry, or replaces the one with the same id.
    public func save(_ entry: FoodEntry) async throws {
        try await writer.write { database in
            try FoodEntryRecord(entry).save(database)
        }
    }

    public func delete(_ id: UUID) async throws {
        _ = try await writer.write { database in
            try FoodEntryRecord.deleteOne(database, key: id.uuidString.lowercased())
        }
    }

    /// Everything eaten on that diary day, in the order it was eaten.
    public func entries(on day: DiaryDay, calendar: DayCalendar) async throws -> [FoodEntry] {
        let range = calendar.range(of: day)
        return try await writer.read { database in
            try FoodEntryRecord
                .filter(Column("time") >= range.lowerBound && Column("time") < range.upperBound)
                .order(Column("time"), Column("createdAt"))
                .fetchAll(database)
                .map(\.entry)
        }
    }

    public func summary(of day: DiaryDay, calendar: DayCalendar) async throws -> DaySummary {
        DaySummary(day: day, entries: try await entries(on: day, calendar: calendar))
    }

    // MARK: - Inputs

    /// Adds the input with its photos, or replaces the one with the same id.
    public func save(_ input: DiaryInput) async throws {
        try await writer.write { database in
            try DiaryInputRecord(input).save(database)
            for photo in input.photos {
                try InputPhotoRecord(photo).save(database)
            }
        }
    }

    /// Everything the person sent on that day, oldest first, with their photos.
    public func inputs(on day: DiaryDay) async throws -> [DiaryInput] {
        let day = day.description
        return try await writer.read { database in
            let records = try DiaryInputRecord
                .filter(Column("day") == day)
                .order(Column("createdAt"))
                .fetchAll(database)
            let ids = records.map { $0.id.uuidString.lowercased() }
            let photos = try InputPhotoRecord
                .filter(ids.contains(Column("inputId")))
                .order(Column("createdAt"))
                .fetchAll(database)
                .map(\.photo)
            return records.compactMap { record in
                record.input(photos: photos.filter { $0.inputID == record.id })
            }
        }
    }

    /// Saves what the input turned into and marks it finished, both or neither.
    public func finish(_ input: DiaryInput, with entries: [FoodEntry], answer: String? = nil) async throws {
        let finished = DiaryInput(
            id: input.id,
            createdAt: input.createdAt,
            day: input.day,
            text: input.text,
            state: .done,
            failure: nil,
            answer: answer,
            photos: input.photos
        )
        try await writer.write { database in
            for entry in entries {
                var linked = entry
                linked.inputID = input.id
                try FoodEntryRecord(linked).save(database)
            }
            try DiaryInputRecord(finished).save(database)
        }
    }

    /// Marks the input as failed, with a line the person will see.
    public func fail(_ input: DiaryInput, because reason: String) async throws {
        var failed = input
        failed.state = .failed
        failed.failure = reason
        try await save(failed)
    }

    /// Removes the input and the rows of its photos; the files are the caller's to clear.
    public func delete(input id: UUID) async throws {
        _ = try await writer.write { database in
            try InputPhotoRecord.filter(Column("inputId") == id.uuidString.lowercased()).deleteAll(database)
            return try DiaryInputRecord.deleteOne(database, key: id.uuidString.lowercased())
        }
    }

    private static var migrator: DatabaseMigrator {
        var migrator = DatabaseMigrator()
        migrator.registerMigration("diary: food entries") { database in
            try database.create(table: FoodEntryRecord.databaseTableName) { table in
                table.primaryKey("id", .text)
                table.column("time", .datetime).notNull().indexed()
                table.column("isTimeApproximate", .boolean).notNull()
                table.column("name", .text).notNull()
                table.column("emoji", .text)
                table.column("amount", .double).notNull()
                table.column("unit", .text).notNull()
                table.column("measuredAmount", .double).notNull()
                table.column("measuredUnit", .text).notNull()
                table.column("energy", .double)
                table.column("protein", .double)
                table.column("fat", .double)
                table.column("carbs", .double)
                table.column("fiber", .double)
                table.column("water", .double)
                table.column("caffeine", .double)
                table.column("alcohol", .double)
                table.column("createdAt", .datetime).notNull()
                table.column("updatedAt", .datetime).notNull()
            }
        }
        migrator.registerMigration("diary: inputs") { database in
            try database.create(table: DiaryInputRecord.databaseTableName) { table in
                table.primaryKey("id", .text)
                table.column("createdAt", .datetime).notNull().indexed()
                table.column("day", .text).notNull().indexed()
                table.column("text", .text).notNull()
                table.column("state", .text).notNull()
                table.column("failure", .text)
                table.column("answer", .text)
            }
            try database.alter(table: FoodEntryRecord.databaseTableName) { table in
                table.add(column: "inputId", .text)
            }
        }
        migrator.registerMigration("diary: photos of an input") { database in
            try database.create(table: InputPhotoRecord.databaseTableName) { table in
                table.primaryKey("id", .text)
                table.column("inputId", .text).notNull().indexed()
                table.column("fileName", .text).notNull()
                table.column("takenAt", .datetime)
                table.column("createdAt", .datetime).notNull()
            }
        }
        return migrator
    }
}
