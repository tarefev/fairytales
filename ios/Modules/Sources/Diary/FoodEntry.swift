import Foundation
import Units

/// One thing eaten or drunk, as it stands in the diary.
public struct FoodEntry: Identifiable, Hashable, Sendable {
    public var id: UUID
    /// When it was eaten. Which day it lands on follows from this and ``DayCalendar``.
    public var time: Date
    /// The time isn't really known, so it was guessed and is shown without a clock.
    public var isTimeApproximate: Bool
    public var name: String
    public var emoji: String?
    /// What the person entered or the AI recognised: "2 slices", "250 g".
    public var quantity: Quantity
    /// The same amount in grams or milliliters; the nutrients below are for it.
    public var measured: Quantity
    public var nutrients: Nutrients
    /// The input this came from, when the AI recognised it.
    public var inputID: UUID?
    public var createdAt: Date
    public var updatedAt: Date

    public init(
        id: UUID = .v7(),
        time: Date,
        isTimeApproximate: Bool = false,
        name: String,
        emoji: String? = nil,
        quantity: Quantity,
        measured: Quantity,
        nutrients: Nutrients = Nutrients(),
        inputID: UUID? = nil,
        createdAt: Date = Date(),
        updatedAt: Date = Date()
    ) {
        self.id = id
        self.time = time
        self.isTimeApproximate = isTimeApproximate
        self.name = name
        self.emoji = emoji
        self.quantity = quantity
        self.measured = measured
        self.nutrients = nutrients
        self.inputID = inputID
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }
}
