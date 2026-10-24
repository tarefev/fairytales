/// Permanent identifier of a unit in the registry, e.g. `g` or `cup_us`.
///
/// Stored records reference units by ID, so an ID is never renamed or reused.
public struct UnitID: RawRepresentable, Hashable, Codable, Sendable, ExpressibleByStringLiteral, CustomStringConvertible {
    public let rawValue: String

    public init(rawValue: String) {
        self.rawValue = rawValue
    }

    public init(stringLiteral value: String) {
        self.init(rawValue: value)
    }

    public var description: String { rawValue }
}

// Lets unit IDs key JSON objects, as in {"slice": {"amount": 30, "unit": "g"}},
// instead of Swift's default array of alternating keys and values.
extension UnitID: CodingKeyRepresentable {}

extension UnitID {
    public static let gram: UnitID = "g"
    public static let milliliter: UnitID = "ml"
    public static let kilocalorie: UnitID = "kcal"
    public static let centimeter: UnitID = "cm"
    /// How vitamins are dosed on labels; how much one is depends on the substance.
    public static let internationalUnit: UnitID = "iu"
}
