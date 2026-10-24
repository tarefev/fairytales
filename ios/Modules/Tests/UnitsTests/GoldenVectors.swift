import Foundation
import Testing
import Units

/// Reference cases shared with the server, stored in `shared/units/` at the repository root.
enum GoldenVectors {
    struct Conversions: Decodable, Sendable {
        var cases: [ConversionCase]
        var errors: [ConversionErrorCase]
    }

    struct ConversionCase: Decodable, Sendable, CustomTestStringConvertible {
        var from: Quantity
        var to: UnitID
        /// Density and sizes of count units; `nil` converts by unit factors alone.
        var product: ProductMeasures?
        var expected: Double

        var testDescription: String { "\(from.amount) \(from.unit) → \(to)\(product == nil ? "" : " with product data")" }
    }

    struct ConversionErrorCase: Decodable, Sendable, CustomTestStringConvertible {
        var from: Quantity
        var to: UnitID
        var product: ProductMeasures?
        var error: String

        var testDescription: String {
            "\(from.amount) \(from.unit) → \(to)\(product == nil ? "" : " with product data") fails with \(error)"
        }
    }

    struct Formatting: Decodable, Sendable {
        var cases: [FormattingCase]
    }

    struct FormattingCase: Decodable, Sendable, CustomTestStringConvertible {
        enum Style: String, Decodable, Sendable {
            case short, long
        }

        var locale: String
        var quantity: Quantity
        var style: Style
        var major: UnitID?
        var minor: UnitID?
        var expected: String

        var testDescription: String { "\(quantity.amount) \(quantity.unit), \(locale), \(style) → \(expected)" }
    }

    struct Parsing: Decodable, Sendable {
        var cases: [ParsingCase]
        var errors: [ParsingErrorCase]
    }

    struct ParsingCase: Decodable, Sendable, CustomTestStringConvertible {
        struct Expected: Decodable, Sendable {
            var amount: Double
            var unit: UnitID?
        }

        var locale: String
        var input: String
        var expected: Expected

        var testDescription: String { "\"\(input)\" in \(locale)" }
    }

    struct ParsingErrorCase: Decodable, Sendable, CustomTestStringConvertible {
        var locale: String
        var input: String
        var error: String

        var testDescription: String { "\"\(input)\" in \(locale) fails with \(error)" }
    }

    struct Substances: Decodable, Sendable {
        var equivalents: [EquivalentCase]
        var internationalUnits: [InternationalUnitCase]
        var alcohol: [AlcoholCase]
        var standardDrinks: [StandardDrinkCase]
    }

    struct EquivalentCase: Decodable, Sendable, CustomTestStringConvertible {
        var quantity: Quantity
        var from: SubstanceID
        var to: SubstanceID
        var expected: Double

        var testDescription: String { "\(quantity.amount) \(quantity.unit) of \(from) as \(to)" }
    }

    struct InternationalUnitCase: Decodable, Sendable, CustomTestStringConvertible {
        var quantity: Quantity
        var substance: SubstanceID
        var to: UnitID
        var expected: Double

        var testDescription: String { "\(quantity.amount) \(quantity.unit) of \(substance) → \(to)" }
    }

    struct AlcoholCase: Decodable, Sendable, CustomTestStringConvertible {
        var drink: Quantity
        /// Alcohol by volume as a share: 0.05 is a 5% beer.
        var abv: Double
        var expected: Double

        var testDescription: String { "\(drink.amount) \(drink.unit) at \(abv)" }
    }

    struct StandardDrinkCase: Decodable, Sendable, CustomTestStringConvertible {
        var region: String?
        var unit: UnitID
        var grams: Double

        var testDescription: String { "\(region ?? "no region") → \(unit)" }
    }

    static func conversions() throws -> Conversions {
        try load("conversions")
    }

    static func formatting() throws -> Formatting {
        try load("formatting")
    }

    static func parsing() throws -> Parsing {
        try load("parsing")
    }

    static func substances() throws -> Substances {
        try load("substance-conversions")
    }

    private static func load<T: Decodable>(_ name: String) throws -> T {
        // Tests/UnitsTests/GoldenVectors.swift → repository root is five levels up.
        let repositoryRoot = URL(filePath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let url = repositoryRoot.appending(path: "shared/units/\(name).json")
        return try JSONDecoder().decode(T.self, from: Data(contentsOf: url))
    }
}

/// Relative comparison for converted amounts; factors are exact but binary floating point is not.
func isClose(_ actual: Double, _ expected: Double, tolerance: Double = 1e-9) -> Bool {
    abs(actual - expected) <= tolerance * max(abs(expected), 1)
}
