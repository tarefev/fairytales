import Foundation
import Testing
import Units

struct QuantityParserTests {
    let registry: UnitRegistry

    init() throws {
        registry = try UnitRegistry.bundled()
    }

    @Test(arguments: try GoldenVectors.parsing().cases)
    func goldenParsing(_ testCase: GoldenVectors.ParsingCase) throws {
        let parser = QuantityParser(registry: registry, locale: Locale(identifier: testCase.locale))
        let parsed = try parser.parse(testCase.input)
        #expect(parsed.unit == testCase.expected.unit)
        #expect(isClose(parsed.amount, testCase.expected.amount), "got \(parsed.amount)")
    }

    @Test(arguments: try GoldenVectors.parsing().errors)
    func goldenParsingError(_ testCase: GoldenVectors.ParsingErrorCase) {
        let parser = QuantityParser(registry: registry, locale: Locale(identifier: testCase.locale))
        let error = #expect(throws: UnitError.self) {
            try parser.parse(testCase.input)
        }
        switch (error, testCase.error) {
        case (.invalidAmount?, "invalidAmount"), (.unrecognizedUnit?, "unrecognizedUnit"), (.ambiguousUnit?, "ambiguousUnit"):
            break
        default:
            Issue.record("expected \(testCase.error), got \(String(describing: error))")
        }
    }

    @Test func labelUnitsAreNeverParsed() throws {
        let parser = QuantityParser(registry: registry, locale: Locale(identifier: "en_US"))
        for unit in registry.units where unit.context == .label {
            let parsed = try parser.parse("1 \(unit.symbol)")
            #expect(parsed.unit != unit.id, "\(unit.id)")
        }
    }

    @Test(arguments: [QuantityFormatter.Style.short, .long])
    func formattedTextReadsBack(style: QuantityFormatter.Style) throws {
        let locale = Locale(identifier: "en_US")
        let formatter = QuantityFormatter(registry: registry, locale: locale)
        let parser = QuantityParser(registry: registry, locale: locale)
        let quantities = [
            Quantity(amount: 1.5, unit: "cup_us"),
            Quantity(amount: 0.25, unit: "tsp_us"),
            Quantity(amount: 250, unit: "g"),
            Quantity(amount: 1234, unit: "g"),
            Quantity(amount: 250, unit: "kcal"),
            Quantity(amount: 12.5, unit: "fl_oz_us"),
            Quantity(amount: 0.5, unit: "slice"),
            Quantity(amount: 3, unit: "piece"),
            Quantity(amount: 2, unit: "serving"),
        ]
        for quantity in quantities {
            let text = try formatter.string(for: quantity, style: style)
            let parsed = try parser.parse(text)
            #expect(parsed.unit == quantity.unit, "\(text)")
            #expect(isClose(parsed.amount, quantity.amount), "\(text)")
        }
    }

    @Test func sharedNameWithoutAFittingVariantIsAmbiguous() throws {
        let json = """
        { "format": 1, "version": 1, "units": [
          { "id": "g", "kind": "mass", "toBase": 1, "symbol": "g", "names": { "one": "gram", "other": "grams" } },
          { "id": "ml", "kind": "volume", "toBase": 1, "symbol": "ml", "names": { "one": "milliliter", "other": "milliliters" } },
          { "id": "kcal", "kind": "energy", "toBase": 1, "symbol": "kcal", "names": { "one": "kilocalorie", "other": "kilocalories" } },
          { "id": "cm", "kind": "length", "toBase": 1, "symbol": "cm", "names": { "one": "centimeter", "other": "centimeters" } },
          { "id": "spoon_fr", "kind": "volume", "toBase": 10, "symbol": "spoon", "names": { "one": "spoon", "other": "spoons" }, "regions": ["FR"] },
          { "id": "spoon_de", "kind": "volume", "toBase": 12, "symbol": "spoon", "names": { "one": "spoon", "other": "spoons" }, "regions": ["DE"] }
        ] }
        """
        let registry = try UnitRegistry(jsonData: Data(json.utf8))
        #expect(throws: UnitError.ambiguousUnit("spoon")) {
            try QuantityParser(registry: registry, locale: Locale(identifier: "en_US")).parse("2 spoon")
        }
        let french = try QuantityParser(registry: registry, locale: Locale(identifier: "en_FR")).parse("2 spoon")
        #expect(french.unit == "spoon_fr")
    }
}
