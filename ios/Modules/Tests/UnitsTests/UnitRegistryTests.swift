import Foundation
import Testing
import Units

struct UnitRegistryTests {
    let registry: UnitRegistry

    init() throws {
        registry = try UnitRegistry.bundled()
    }

    @Test func bundledRegistryLoads() {
        #expect(registry.version == 6)
        #expect(registry.unit("cup_us")?.toBase == 236.5882365)
        #expect(registry.unit("stone") == nil)
    }

    @Test func displayDataLoads() throws {
        let cup = try #require(registry.unit("cup_us"))
        #expect(cup.symbolPlural == "cups")
        #expect(cup.rounding.decimals == 2)
        let gram = try #require(registry.unit(.gram))
        #expect(gram.rounding.integerFrom == 10)
        let calories = try #require(registry.unit(.kilocalorie).flatMap { $0.display["US"] })
        #expect(calories.symbol == "cal")
        #expect(calories.names?.other == "calories")
    }

    @Test func displayKeysHaveDefaults() throws {
        let json = unitJSON(id: "plain", kind: "mass", toBase: 2)
        let plain = try #require(try UnitRegistry(jsonData: registryJSON(extraUnits: [json])).unit("plain"))
        #expect(plain.symbolPlural == nil)
        #expect(plain.rounding.decimals == 1)
        #expect(plain.rounding.integerFrom == nil)
        #expect(plain.display.isEmpty)
    }

    @Test(arguments: QuantityKind.allCases.filter { $0 != .count })
    func everyKindHasItsBaseUnit(kind: QuantityKind) throws {
        let baseID = try #require(kind.baseUnit)
        let base = try #require(registry.unit(baseID))
        #expect(base.kind == kind)
        #expect(base.toBase == 1)
    }

    @Test func optionalKeysHaveDefaults() throws {
        let gram = try #require(registry.unit(.gram))
        #expect(gram.regions.isEmpty)
        #expect(gram.fractions == false)
        #expect(gram.context == nil)
    }

    @Test(arguments: ["cup_us", "tbsp_us", "tsp_us", "cup_metric", "tbsp_metric", "tsp_metric", "cup_jp"] as [UnitID])
    func cupsAndSpoonsUseFractions(id: UnitID) throws {
        #expect(try #require(registry.unit(id)).fractions)
    }

    @Test func regionalVariantsOfTheCup() throws {
        #expect(try #require(registry.unit("cup_us")).regions == ["US"])
        #expect(try #require(registry.unit("cup_jp")).regions == ["JP"])
        #expect(try #require(registry.unit("go_jp")).regions == ["JP"])
        // The metric cup is the default wherever no regional variant applies.
        #expect(try #require(registry.unit("cup_metric")).regions.isEmpty)
    }

    @Test func onlyLabelUnitsCarryTheLabelContext() {
        let labelUnits = registry.units.filter { $0.context == .label }.map(\.id)
        #expect(labelUnits == ["cup_us_label", "fl_oz_us_label", "oz_label", "tbsp_us_label", "tsp_us_label"])
    }

    @Test func countUnitsStandAlone() {
        let countUnits = registry.units(of: .count)
        #expect(countUnits.map(\.id) == [
            "bar", "bottle", "bowl", "can", "clove", "glass", "handful", "iu", "packet",
            "piece", "plate", "scoop", "serving", "shot", "slice", "stick",
        ])
        #expect(QuantityKind.count.baseUnit == nil)
        for unit in countUnits {
            #expect(unit.toBase == 1, "\(unit.id)")
            // Pieces and servings are shown as fractions, international units are not.
            #expect(unit.fractions == (unit.id != .internationalUnit), "\(unit.id)")
            #expect(unit.regions.isEmpty, "\(unit.id)")
            #expect(unit.context == nil, "\(unit.id)")
        }
    }

    @Test func unitsWithAContextHaveNoInputAliases() {
        for unit in registry.units where unit.context != nil {
            #expect(unit.aliases.isEmpty, "\(unit.id)")
        }
    }

    @Test func unknownContextFromANewerRegistryStillLoads() throws {
        let future = unitJSON(id: "spoon_future", kind: "volume", toBase: 10, extra: #", "context": "future""#)
        let registry = try UnitRegistry(jsonData: registryJSON(extraUnits: [future]))
        #expect(registry.unit("spoon_future")?.context?.rawValue == "future")
    }

    @Test func rejectsUnsupportedFormat() {
        #expect(throws: UnitError.invalidRegistry("unsupported registry format 2")) {
            try UnitRegistry(jsonData: registryJSON(format: 2))
        }
    }

    @Test func rejectsDuplicateIDs() {
        #expect(throws: UnitError.invalidRegistry("duplicate unit id g")) {
            try UnitRegistry(jsonData: registryJSON(extraUnits: [unitJSON(id: "g", kind: "mass", toBase: 2)]))
        }
    }

    @Test(arguments: [0.0, -1.0])
    func rejectsNonPositiveFactors(factor: Double) {
        #expect(throws: UnitError.invalidRegistry("unit bad has a non-positive factor")) {
            try UnitRegistry(jsonData: registryJSON(extraUnits: [unitJSON(id: "bad", kind: "mass", toBase: factor)]))
        }
    }

    @Test func rejectsCountUnitWithAFactor() {
        #expect(throws: UnitError.invalidRegistry("count unit dozen must have factor 1")) {
            try UnitRegistry(jsonData: registryJSON(extraUnits: [unitJSON(id: "dozen", kind: "count", toBase: 12)]))
        }
    }

    @Test func rejectsMissingBaseUnit() {
        #expect(throws: UnitError.invalidRegistry("base unit cm of length is missing")) {
            try UnitRegistry(jsonData: registryJSON(bases: ["g": "mass", "ml": "volume", "kcal": "energy"]))
        }
    }

    @Test func rejectsBaseUnitWithWrongFactor() {
        let bases = ["ml": "volume", "kcal": "energy", "cm": "length"]
        let wrongGram = unitJSON(id: "g", kind: "mass", toBase: 1000)
        #expect(throws: UnitError.invalidRegistry("base unit g must be mass with factor 1")) {
            try UnitRegistry(jsonData: registryJSON(bases: bases, extraUnits: [wrongGram]))
        }
    }
}

private let allBases = ["g": "mass", "ml": "volume", "kcal": "energy", "cm": "length"]

private func unitJSON(id: String, kind: String, toBase: Double, extra: String = "") -> String {
    #"{ "id": "\#(id)", "kind": "\#(kind)", "toBase": \#(toBase), "symbol": "\#(id)", "names": { "one": "\#(id)", "other": "\#(id)" }\#(extra) }"#
}

private func registryJSON(format: Int = 1, bases: [String: String] = allBases, extraUnits: [String] = []) -> Data {
    let units = bases.sorted { $0.key < $1.key }.map { unitJSON(id: $0.key, kind: $0.value, toBase: 1) } + extraUnits
    return Data(#"{ "format": \#(format), "version": 1, "units": [\#(units.joined(separator: ","))] }"#.utf8)
}
