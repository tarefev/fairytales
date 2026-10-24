import Foundation
import Testing
import Units

struct SubstanceRegistryTests {
    let registry: SubstanceRegistry

    init() throws {
        registry = try SubstanceRegistry.bundled()
    }

    @Test func bundledRegistryLoads() throws {
        #expect(registry.version == 1)
        #expect(registry.substances.map(\.id) == [
            "alcohol", "salt", "sodium", "vitamin_a_beta_carotene", "vitamin_a_retinol",
            "vitamin_d", "vitamin_e_natural", "vitamin_e_synthetic",
        ])
        #expect(try #require(registry.substance(.alcohol)).density == 0.789)
        #expect(try #require(registry.substance("vitamin_d")).perIU == Quantity(amount: 0.025, unit: "mcg"))
        #expect(registry.substance("vitamin_k") == nil)
    }

    @Test func equivalentsWorkBothWays() throws {
        #expect(try registry.factor(from: .sodium, to: .salt) == 2.54)
        #expect(try registry.factor(from: .salt, to: .sodium) == 1 / 2.54)
        #expect(try registry.factor(from: .salt, to: .salt) == 1)
    }

    @Test func unknownSubstanceOrEquivalent() {
        #expect(throws: UnitError.unknownSubstance("vitamin_k")) {
            try registry.factor(from: "vitamin_k", to: .salt)
        }
        #expect(throws: UnitError.unknownSubstance("vitamin_k")) {
            try registry.factor(from: .salt, to: "vitamin_k")
        }
        #expect(throws: UnitError.unknownEquivalent(from: .salt, to: .alcohol)) {
            try registry.factor(from: .salt, to: .alcohol)
        }
    }

    @Test func rejectsUnsupportedFormat() {
        #expect(throws: UnitError.invalidRegistry("unsupported substance registry format 2")) {
            try SubstanceRegistry(jsonData: registryJSON(format: 2, substances: [#"{ "id": "salt" }"#]))
        }
    }

    @Test func rejectsDuplicateIDs() {
        #expect(throws: UnitError.invalidRegistry("duplicate substance id salt")) {
            try SubstanceRegistry(jsonData: registryJSON(substances: [#"{ "id": "salt" }"#, #"{ "id": "salt" }"#]))
        }
    }

    @Test(arguments: [0.0, -1.0])
    func rejectsNonPositiveDensity(density: Double) {
        #expect(throws: UnitError.invalidRegistry("substance oil has a non-positive density")) {
            try SubstanceRegistry(jsonData: registryJSON(substances: [#"{ "id": "oil", "density": \#(density) }"#]))
        }
    }

    @Test func rejectsNonPositiveInternationalUnit() {
        let vitamin = #"{ "id": "vitamin_d", "perIU": { "amount": 0, "unit": "mcg" } }"#
        #expect(throws: UnitError.invalidRegistry("substance vitamin_d has a non-positive international unit")) {
            try SubstanceRegistry(jsonData: registryJSON(substances: [vitamin]))
        }
    }

    @Test func rejectsEquivalentToItself() {
        #expect(throws: UnitError.invalidRegistry("substance salt is equivalent to itself")) {
            try SubstanceRegistry(jsonData: registryJSON(substances: [#"{ "id": "salt", "equivalents": { "salt": 2 } }"#]))
        }
    }

    @Test func rejectsUnknownEquivalent() {
        #expect(throws: UnitError.invalidRegistry("equivalent sugar of salt is not a known substance")) {
            try SubstanceRegistry(jsonData: registryJSON(substances: [#"{ "id": "salt", "equivalents": { "sugar": 2 } }"#]))
        }
    }

    @Test func rejectsEquivalenceDeclaredTwice() {
        let substances = [
            #"{ "id": "sodium", "equivalents": { "salt": 2.54 } }"#,
            #"{ "id": "salt", "equivalents": { "sodium": 0.4 } }"#,
        ]
        #expect(throws: UnitError.invalidRegistry("equivalent salt to sodium is declared twice")) {
            try SubstanceRegistry(jsonData: registryJSON(substances: substances))
        }
    }

    @Test(arguments: [0.0, -1.0])
    func rejectsNonPositiveFactor(factor: Double) {
        #expect(throws: UnitError.invalidRegistry("equivalent sodium to salt has a non-positive factor")) {
            let substances = [#"{ "id": "salt" }"#, #"{ "id": "sodium", "equivalents": { "salt": \#(factor) } }"#]
            return try SubstanceRegistry(jsonData: registryJSON(substances: substances))
        }
    }
}

private func registryJSON(format: Int = 1, substances: [String]) -> Data {
    Data(#"{ "format": \#(format), "version": 1, "substances": [\#(substances.joined(separator: ","))] }"#.utf8)
}
