import Testing
@testable import Units

struct KitchenFractionTests {
    @Test(arguments: [
        (0.5, 0, 1, 2),
        (0.25, 0, 1, 4),
        (0.75, 0, 3, 4),
        (0.125, 0, 1, 8),
        (0.333, 0, 1, 3),
        (0.667, 0, 2, 3),
        (1.37, 1, 3, 8),
        (1.45, 1, 1, 2),
        (2.0, 2, 0, 1),
        (0.97, 1, 0, 1),
    ] as [(Double, Int, Int, Int)])
    func snapsToEighthsOrThirds(value: Double, whole: Int, numerator: Int, denominator: Int) throws {
        let fraction = try #require(KitchenFraction(value))
        #expect(fraction.whole == whole)
        #expect(fraction.numerator == numerator)
        #expect(fraction.denominator == denominator)
    }

    @Test(arguments: [0.02, -1.0, .nan, .infinity])
    func rejectsValuesItCannotShow(value: Double) {
        #expect(KitchenFraction(value) == nil)
    }

    @Test func zeroIsAWholeNumber() throws {
        let zero = try #require(KitchenFraction(0))
        #expect(zero.value == 0)
        #expect(zero.glyph == nil)
    }
}
