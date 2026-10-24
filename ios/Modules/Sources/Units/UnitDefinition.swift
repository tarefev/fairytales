/// A unit as described in the registry data.
public struct UnitDefinition: Hashable, Codable, Sendable {
    public var id: UnitID
    public var kind: QuantityKind
    /// How many base units of `kind` one of this unit equals.
    /// A count unit is its own base, so its factor is 1.
    public var toBase: Double
    public var symbol: String
    /// Short form for amounts other than one, when it differs from `symbol`: "cups" for "cup".
    public var symbolPlural: String?
    public var names: Names
    /// Spellings accepted when parsing user input, in addition to `symbol`.
    public var aliases: [String]
    /// ISO 3166-1 region codes where this is the customary variant, e.g. `cup_us` in `US`.
    /// Empty means the default everywhere else, e.g. the 250 ml metric cup.
    public var regions: [String]
    /// Whether amounts are shown as kitchen fractions, e.g. "1 ½ cups".
    public var fractions: Bool
    /// How decimal amounts are rounded for display.
    public var rounding: Rounding
    /// Region-specific symbols and names, keyed by ISO 3166-1 region code: "cal" for `kcal` in `US`.
    public var display: [String: DisplayOverride]
    /// `nil` means general use; see ``UnitContext``.
    public var context: UnitContext?

    public struct Names: Hashable, Codable, Sendable {
        public var one: String
        public var other: String
    }

    public struct Rounding: Hashable, Codable, Sendable {
        /// Most decimal places shown.
        public var decimals: Int
        /// From this amount on, whole numbers are shown: grams get one decimal below 10 g, none from 10 g.
        public var integerFrom: Double?

        func decimals(for amount: Double) -> Int {
            if let integerFrom, abs(amount) >= integerFrom {
                return 0
            }
            return decimals
        }
    }

    public struct DisplayOverride: Hashable, Codable, Sendable {
        public var symbol: String?
        public var symbolPlural: String?
        public var names: Names?
    }
}

extension UnitDefinition {
    /// Whether an amount can be shown in this unit and a smaller one together, like "5 ft 11 in":
    /// both are of the same kind, and this unit holds a whole number of the smaller ones, as 1 ft = 12 in.
    func formsCompound(with minor: UnitDefinition) -> Bool {
        let ratio = toBase / minor.toBase
        return kind == minor.kind && ratio >= 2 && abs(ratio - ratio.rounded()) <= ratio * 1e-9
    }
}

extension UnitDefinition {
    private enum CodingKeys: String, CodingKey {
        case id, kind, toBase, symbol, symbolPlural, names, aliases, regions, fractions, rounding, display, context
    }

    // Optional keys keep the registry JSON short: most units have no aliases, are used
    // everywhere, are shown as decimals with one place and are for general use.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UnitID.self, forKey: .id)
        kind = try container.decode(QuantityKind.self, forKey: .kind)
        toBase = try container.decode(Double.self, forKey: .toBase)
        symbol = try container.decode(String.self, forKey: .symbol)
        symbolPlural = try container.decodeIfPresent(String.self, forKey: .symbolPlural)
        names = try container.decode(Names.self, forKey: .names)
        aliases = try container.decodeIfPresent([String].self, forKey: .aliases) ?? []
        regions = try container.decodeIfPresent([String].self, forKey: .regions) ?? []
        fractions = try container.decodeIfPresent(Bool.self, forKey: .fractions) ?? false
        rounding = try container.decodeIfPresent(Rounding.self, forKey: .rounding) ?? Rounding(decimals: 1)
        display = try container.decodeIfPresent([String: DisplayOverride].self, forKey: .display) ?? [:]
        context = try container.decodeIfPresent(UnitContext.self, forKey: .context)
    }
}
