import Testing
import Units

struct QuantityConverterTests {
    let converter: QuantityConverter

    init() throws {
        converter = QuantityConverter(registry: try UnitRegistry.bundled())
    }

    @Test(arguments: try GoldenVectors.conversions().cases)
    func goldenConversion(_ testCase: GoldenVectors.ConversionCase) throws {
        let result = try converter.convert(testCase.from, to: testCase.to, using: testCase.product ?? ProductMeasures())
        #expect(result.unit == testCase.to)
        #expect(isClose(result.amount, testCase.expected), "got \(result.amount)")
    }

    @Test(arguments: try GoldenVectors.conversions().errors)
    func goldenConversionError(_ testCase: GoldenVectors.ConversionErrorCase) {
        let error = #expect(throws: UnitError.self) {
            try converter.convert(testCase.from, to: testCase.to, using: testCase.product ?? ProductMeasures())
        }
        switch (error, testCase.error) {
        case (.incompatibleKinds?, "incompatibleKinds"), (.unknownUnit?, "unknownUnit"),
             (.unknownDensity?, "unknownDensity"), (.unknownSize?, "unknownSize"):
            break
        default:
            Issue.record("expected \(testCase.error), got \(String(describing: error))")
        }
    }

    @Test(arguments: QuantityKind.allCases.filter { $0 != .count })
    func roundTripsWithinKind(kind: QuantityKind) throws {
        let units = converter.registry.units(of: kind)
        for source in units {
            for destination in units {
                for amount in [0.0, 0.125, 1, 2.5, 453.59237, 1_000_000] {
                    let original = Quantity(amount: amount, unit: source.id)
                    let there = try converter.convert(original, to: destination.id)
                    let back = try converter.convert(there, to: source.id)
                    #expect(isClose(back.amount, amount), "\(source.id) → \(destination.id) → \(source.id)")
                }
            }
        }
    }

    @Test func convertingToSameUnitKeepsTheExactAmount() throws {
        let third = Quantity(amount: 1.0 / 3.0, unit: "cup_us")
        #expect(try converter.convert(third, to: "cup_us") == third)
        let slice = Quantity(amount: 1.0 / 3.0, unit: "slice")
        #expect(try converter.convert(slice, to: "slice") == slice)
    }

    @Test func baseQuantityUsesTheKindsBaseUnit() throws {
        #expect(try converter.baseQuantity(of: Quantity(amount: 2, unit: "cup_us")) == Quantity(amount: 473.176473, unit: .milliliter))
        #expect(try converter.baseQuantity(of: Quantity(amount: 5, unit: "kcal")) == Quantity(amount: 5, unit: .kilocalorie))
    }

    @Test func countUnitsAreMeasuredByTheirSize() throws {
        let soda = ProductMeasures(sizes: ["can": Quantity(amount: 12, unit: "fl_oz_us")])
        let cans = try converter.baseQuantity(of: Quantity(amount: 2, unit: "can"), using: soda)
        #expect(cans.unit == .milliliter)
        #expect(isClose(cans.amount, 709.7647095))
        #expect(throws: UnitError.unknownSize("can")) {
            try converter.baseQuantity(of: Quantity(amount: 2, unit: "can"))
        }
    }

    /// A product with a density and a size for every count unit, half by weight and half by volume.
    private func productWithAllSizes() -> ProductMeasures {
        var sizes: [UnitID: Quantity] = [:]
        for (index, unit) in converter.registry.units(of: .count).enumerated() {
            sizes[unit.id] = index.isMultiple(of: 2)
                ? Quantity(amount: 20 + Double(index), unit: .gram)
                : Quantity(amount: 100 + Double(index), unit: .milliliter)
        }
        return ProductMeasures(density: 0.8, sizes: sizes)
    }

    @Test func productConversionsRoundTrip() throws {
        let product = productWithAllSizes()
        let units = converter.registry.units(of: .count).map(\.id) + ["g", "oz", "ml", "cup_us", "tbsp_metric"]
        for source in units {
            for destination in units {
                let original = Quantity(amount: 1.5, unit: source)
                let there = try converter.convert(original, to: destination, using: product)
                let back = try converter.convert(there, to: source, using: product)
                #expect(isClose(back.amount, 1.5), "\(source) → \(destination) → \(source)")
            }
        }
    }

    @Test func productConversionsAgreeAcrossPaths() throws {
        let product = productWithAllSizes()
        let units: [UnitID] = ["slice", "can", "serving", "g", "oz", "ml", "cup_us"]
        for source in units {
            for middle in units {
                for destination in units {
                    let original = Quantity(amount: 2, unit: source)
                    let direct = try converter.convert(original, to: destination, using: product)
                    let throughMiddle = try converter.convert(
                        converter.convert(original, to: middle, using: product),
                        to: destination,
                        using: product
                    )
                    #expect(isClose(throughMiddle.amount, direct.amount), "\(source) → \(middle) → \(destination)")
                }
            }
        }
    }
}
