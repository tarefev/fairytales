import Foundation
import GRDB
import Units

/// How a food entry sits in the database: one flat row, so SQL can add the numbers up
/// and later versions can add columns without touching the ones already there.
struct FoodEntryRecord: Codable, FetchableRecord, PersistableRecord {
    static let databaseTableName = "foodEntry"

    // Readable ids in the file, and the same text the server will see.
    static func databaseUUIDEncodingStrategy(for column: String) -> DatabaseUUIDEncodingStrategy {
        .lowercaseString
    }

    var id: UUID
    var time: Date
    var isTimeApproximate: Bool
    var name: String
    var emoji: String?
    var amount: Double
    var unit: String
    var measuredAmount: Double
    var measuredUnit: String
    var energy: Double?
    var protein: Double?
    var fat: Double?
    var carbs: Double?
    var fiber: Double?
    var water: Double?
    var caffeine: Double?
    var alcohol: Double?
    var inputId: UUID?
    var createdAt: Date
    var updatedAt: Date
}

extension FoodEntryRecord {
    init(_ entry: FoodEntry) {
        id = entry.id
        time = entry.time
        isTimeApproximate = entry.isTimeApproximate
        name = entry.name
        emoji = entry.emoji
        amount = entry.quantity.amount
        unit = entry.quantity.unit.rawValue
        measuredAmount = entry.measured.amount
        measuredUnit = entry.measured.unit.rawValue
        energy = entry.nutrients.energy
        protein = entry.nutrients.protein
        fat = entry.nutrients.fat
        carbs = entry.nutrients.carbs
        fiber = entry.nutrients.fiber
        water = entry.nutrients.water
        caffeine = entry.nutrients.caffeine
        alcohol = entry.nutrients.alcohol
        inputId = entry.inputID
        createdAt = entry.createdAt
        updatedAt = entry.updatedAt
    }

    var entry: FoodEntry {
        FoodEntry(
            id: id,
            time: time,
            isTimeApproximate: isTimeApproximate,
            name: name,
            emoji: emoji,
            quantity: Quantity(amount: amount, unit: UnitID(rawValue: unit)),
            measured: Quantity(amount: measuredAmount, unit: UnitID(rawValue: measuredUnit)),
            nutrients: Nutrients(
                energy: energy,
                protein: protein,
                fat: fat,
                carbs: carbs,
                fiber: fiber,
                water: water,
                caffeine: caffeine,
                alcohol: alcohol
            ),
            inputID: inputId,
            createdAt: createdAt,
            updatedAt: updatedAt
        )
    }
}
