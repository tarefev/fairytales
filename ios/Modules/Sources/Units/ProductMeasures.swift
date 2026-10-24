/// What conversions need to know about one product beyond unit factors: its density,
/// for weight ↔ volume, and the size of its pieces, slices and servings.
///
/// The data comes from the catalog, a label or the AI. The units module knows nothing
/// about products and takes it from the caller.
public struct ProductMeasures: Hashable, Sendable {
    /// Grams in one milliliter: 1 for water, about 0.53 for flour (125 g in a US cup).
    public var density: Double?
    /// What one count unit of this product weighs or holds, keyed by that unit:
    /// a slice of this bread is 30 g, a can of this soda is 355 ml.
    /// A size that isn't a positive weight or volume counts as unknown.
    public var sizes: [UnitID: Quantity]

    public init(density: Double? = nil, sizes: [UnitID: Quantity] = [:]) {
        self.density = density
        self.sizes = sizes
    }
}

// Stored with the food it describes, in a shape any platform reads as is:
// {"density": 0.53, "sizes": {"slice": {"amount": 30, "unit": "g"}}}.
extension ProductMeasures: Codable {
    private enum CodingKeys: String, CodingKey {
        case density, sizes
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        density = try container.decodeIfPresent(Double.self, forKey: .density)
        sizes = try container.decodeIfPresent([UnitID: Quantity].self, forKey: .sizes) ?? [:]
    }
}
