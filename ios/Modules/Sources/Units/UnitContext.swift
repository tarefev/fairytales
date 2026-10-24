/// Where a unit may be used. A unit without a context is for general use.
///
/// A struct rather than an enum: a newer registry may bring contexts this app version
/// doesn't know, and such units must still load (and are simply not treated as general use).
public struct UnitContext: RawRepresentable, Hashable, Codable, Sendable, ExpressibleByStringLiteral, CustomStringConvertible {
    public let rawValue: String

    public init(rawValue: String) {
        self.rawValue = rawValue
    }

    public init(stringLiteral value: String) {
        self.init(rawValue: value)
    }

    public var description: String { rawValue }
}

extension UnitContext {
    /// Rounded values printed on US nutrition labels, such as the FDA's 240 ml cup.
    /// Used only when reading labels, never offered for user input.
    public static let label: UnitContext = "label"

    /// Standard drinks of alcohol, sized by country. Used only when showing how much
    /// alcohol someone had, never offered for user input or as a weight for food.
    public static let standardDrink: UnitContext = "standard_drink"
}
