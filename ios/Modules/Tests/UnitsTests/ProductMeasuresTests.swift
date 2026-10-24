import Foundation
import Testing
import Units

struct ProductMeasuresTests {
    @Test func storedInAPlainShape() throws {
        let bread = ProductMeasures(density: 0.25, sizes: ["slice": Quantity(amount: 30, unit: .gram)])
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        let json = try #require(String(data: encoder.encode(bread), encoding: .utf8))
        #expect(json == #"{"density":0.25,"sizes":{"slice":{"amount":30,"unit":"g"}}}"#)
        #expect(try JSONDecoder().decode(ProductMeasures.self, from: Data(json.utf8)) == bread)
    }

    @Test func missingKeysMeanNothingIsKnown() throws {
        #expect(try JSONDecoder().decode(ProductMeasures.self, from: Data("{}".utf8)) == ProductMeasures())
    }
}
