/// An amount in a specific unit, e.g. 1.5 `cup_us`.
public struct Quantity: Hashable, Codable, Sendable {
    public var amount: Double
    public var unit: UnitID

    public init(amount: Double, unit: UnitID) {
        self.amount = amount
        self.unit = unit
    }
}
