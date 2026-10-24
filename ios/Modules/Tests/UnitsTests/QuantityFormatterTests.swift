import Foundation
import Testing
import Units

struct QuantityFormatterTests {
    let registry: UnitRegistry

    init() throws {
        registry = try UnitRegistry.bundled()
    }

    @Test(arguments: try GoldenVectors.formatting().cases)
    func goldenFormatting(_ testCase: GoldenVectors.FormattingCase) throws {
        let formatter = QuantityFormatter(registry: registry, locale: Locale(identifier: testCase.locale))
        let style: QuantityFormatter.Style = testCase.style == .long ? .long : .short
        let text = if let major = testCase.major, let minor = testCase.minor {
            try formatter.string(for: testCase.quantity, major: major, minor: minor, style: style)
        } else {
            try formatter.string(for: testCase.quantity, style: style)
        }
        #expect(text == testCase.expected)
    }

    @Test func compoundNeedsUnitsThatPairUp() {
        let formatter = QuantityFormatter(registry: registry, locale: Locale(identifier: "en_US"))
        let pound = Quantity(amount: 1, unit: "lb")
        #expect(throws: UnitError.invalidCompound(major: "oz", minor: "lb")) {
            try formatter.string(for: pound, major: "oz", minor: "lb")
        }
        #expect(throws: UnitError.invalidCompound(major: "ft", minor: "oz")) {
            try formatter.string(for: pound, major: "ft", minor: "oz")
        }
        // A kilogram is 2.2 pounds, not a whole number.
        #expect(throws: UnitError.invalidCompound(major: "kg", minor: "lb")) {
            try formatter.string(for: pound, major: "kg", minor: "lb")
        }
        #expect(throws: UnitError.incompatibleKinds(from: .energy, to: .mass)) {
            try formatter.string(for: Quantity(amount: 1, unit: "kcal"), major: "lb", minor: "oz")
        }
    }

    @Test func displayUnitConvertsBeforeFormatting() throws {
        let formatter = QuantityFormatter(registry: registry, locale: Locale(identifier: "en_US"))
        let weight = Quantity(amount: 68.1, unit: "kg")
        #expect(try formatter.string(for: weight, in: .single("lb")) == "150.1 lb")
        #expect(try formatter.string(for: weight, in: .compound(major: "lb", minor: "oz")) == "150 lb 2 oz")
        #expect(try formatter.string(for: weight, in: .single("kg"), style: .long) == "68.1 kilograms")
        #expect(throws: UnitError.incompatibleKinds(from: .mass, to: .energy)) {
            try formatter.string(for: weight, in: .single("kcal"))
        }
    }

    @Test func unknownUnitThrows() {
        let formatter = QuantityFormatter(registry: registry, locale: Locale(identifier: "en_US"))
        #expect(throws: UnitError.unknownUnit("stone")) {
            try formatter.string(for: Quantity(amount: 1, unit: "stone"))
        }
    }
}
