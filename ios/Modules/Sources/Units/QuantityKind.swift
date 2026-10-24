/// What a quantity measures. Units convert by factor only within one kind;
/// between weight, volume and count units, conversion needs the product's data.
public enum QuantityKind: String, Codable, Sendable, CaseIterable {
    case mass
    case volume
    case energy
    case length
    /// Pieces, slices, servings. How much one is depends on the product: a slice of bread
    /// isn't a slice of pizza, so count units don't convert into each other by factor.
    case count

    /// The unit every quantity of this kind is stored and converted through.
    /// Count has none: each count unit stands alone, and its size comes from the product.
    public var baseUnit: UnitID? {
        switch self {
        case .mass: .gram
        case .volume: .milliliter
        case .energy: .kilocalorie
        case .length: .centimeter
        case .count: nil
        }
    }
}
