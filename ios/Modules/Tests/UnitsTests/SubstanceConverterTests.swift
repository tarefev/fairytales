import Foundation
import Testing
import Units

struct SubstanceConverterTests {
    let converter: SubstanceConverter

    init() throws {
        converter = SubstanceConverter(units: try UnitRegistry.bundled(), substances: try SubstanceRegistry.bundled())
    }

    @Test(arguments: try GoldenVectors.substances().equivalents)
    func goldenEquivalent(_ testCase: GoldenVectors.EquivalentCase) throws {
        let result = try converter.convert(testCase.quantity, from: testCase.from, to: testCase.to)
        #expect(result.unit == testCase.quantity.unit)
        #expect(isClose(result.amount, testCase.expected), "got \(result.amount)")
    }

    @Test(arguments: try GoldenVectors.substances().internationalUnits)
    func goldenInternationalUnit(_ testCase: GoldenVectors.InternationalUnitCase) throws {
        let result = try converter.convert(testCase.quantity, of: testCase.substance, to: testCase.to)
        #expect(result.unit == testCase.to)
        #expect(isClose(result.amount, testCase.expected), "got \(result.amount)")
    }

    @Test(arguments: try GoldenVectors.substances().alcohol)
    func goldenAlcohol(_ testCase: GoldenVectors.AlcoholCase) throws {
        let result = try converter.alcohol(in: testCase.drink, abv: testCase.abv)
        #expect(result.unit == .gram)
        #expect(isClose(result.amount, testCase.expected), "got \(result.amount)")
    }

    @Test(arguments: try GoldenVectors.substances().standardDrinks)
    func goldenStandardDrink(_ testCase: GoldenVectors.StandardDrinkCase) throws {
        let drink = try #require(converter.standardDrink(in: testCase.region))
        #expect(drink.id == testCase.unit)
        #expect(drink.kind == .mass)
        #expect(drink.toBase == testCase.grams)
    }

    @Test func alcoholShowsAsStandardDrinks() throws {
        let beer = try converter.alcohol(in: Quantity(amount: 500, unit: .milliliter), abv: 0.05)
        #expect(isClose(beer.amount, 19.725))

        let units = QuantityConverter(registry: converter.units)
        let formatter = QuantityFormatter(registry: converter.units, locale: Locale(identifier: "en_US"))
        let unitedStates = try #require(converter.standardDrink(in: "US"))
        #expect(try formatter.string(for: units.convert(beer, to: unitedStates.id)) == "1.4 drinks")
        let korea = try #require(converter.standardDrink(in: "KR"))
        #expect(try formatter.string(for: units.convert(beer, to: korea.id), style: .long) == "2.8 standard drinks")
        #expect(try formatter.string(for: Quantity(amount: 1, unit: "drink_us"), style: .long) == "1 standard drink")
    }

    @Test func standardDrinksAreNeverTypedIn() {
        let parser = QuantityParser(registry: converter.units, locale: Locale(identifier: "en_US"))
        #expect(throws: UnitError.unrecognizedUnit("drinks")) {
            try parser.parse("2 drinks")
        }
    }

    @Test func saltOnALabelComesFromSodium() throws {
        let sodium = Quantity(amount: 1200, unit: "mg")
        let salt = try converter.convert(sodium, from: .sodium, to: .salt)
        let formatter = QuantityFormatter(registry: converter.units, locale: Locale(identifier: "en_JP"))
        #expect(try formatter.string(for: QuantityConverter(registry: converter.units).convert(salt, to: .gram)) == "3 g")
    }

    @Test func unknownSubstanceOrMissingData() {
        #expect(throws: UnitError.unknownSubstance("vitamin_k")) {
            try converter.convert(Quantity(amount: 1, unit: .internationalUnit), of: "vitamin_k", to: "mcg")
        }
        #expect(throws: UnitError.unknownEquivalent(from: .sodium, to: .alcohol)) {
            try converter.convert(Quantity(amount: 1, unit: .gram), from: .sodium, to: .alcohol)
        }
        // Sodium is not dosed in international units.
        #expect(throws: UnitError.unknownSize(.internationalUnit)) {
            try converter.convert(Quantity(amount: 1, unit: .internationalUnit), of: .sodium, to: "mg")
        }
    }

    @Test(arguments: [-0.1, 1.5, Double.nan])
    func strengthOutsideItsRangeIsRejected(abv: Double) {
        #expect(throws: UnitError.invalidAmount("abv \(abv)")) {
            try converter.alcohol(in: Quantity(amount: 100, unit: .milliliter), abv: abv)
        }
    }

    @Test func alcoholNeedsTheDrinksVolume() {
        #expect(throws: UnitError.unknownDensity) {
            try converter.alcohol(in: Quantity(amount: 100, unit: .gram), abv: 0.05)
        }
    }
}
