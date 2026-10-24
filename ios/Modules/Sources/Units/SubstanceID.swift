/// Permanent identifier of a substance whose amounts depend on what it is:
/// `sodium`, `alcohol`, `vitamin_d`.
///
/// Stored records reference it, so an ID is never renamed or reused.
public struct SubstanceID: RawRepresentable, Hashable, Codable, Sendable, ExpressibleByStringLiteral, CustomStringConvertible {
    public let rawValue: String

    public init(rawValue: String) {
        self.rawValue = rawValue
    }

    public init(stringLiteral value: String) {
        self.init(rawValue: value)
    }

    public var description: String { rawValue }
}

// Lets substance IDs key JSON objects, as in {"salt": 2.54}.
extension SubstanceID: CodingKeyRepresentable {}

extension SubstanceID {
    public static let sodium: SubstanceID = "sodium"
    /// Table salt: what Japanese labels print instead of sodium.
    public static let salt: SubstanceID = "salt"
    /// Pure alcohol, what grams of alcohol and standard drinks measure.
    public static let alcohol: SubstanceID = "alcohol"
}
