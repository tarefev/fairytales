public enum UnitError: Error, Equatable, Sendable {
    case unknownUnit(UnitID)
    /// Kinds that never convert into each other, such as energy and mass.
    case incompatibleKinds(from: QuantityKind, to: QuantityKind)
    /// Weight ↔ volume needs the product's density, and it isn't known.
    case unknownDensity
    /// A piece, slice or serving needs its size for this product, and it isn't known.
    case unknownSize(UnitID)
    /// A two-unit form needs units of the same kind, with a whole number of the minor unit
    /// in the major one: lb + oz and ft + in work, oz + lb and kg + lb don't.
    case invalidCompound(major: UnitID, minor: UnitID)
    case invalidRegistry(String)
    /// Typed text with no readable amount: "", "cup", "1/0", "-2 g".
    case invalidAmount(String)
    /// Typed unit name that no general-use unit has: "stone".
    case unrecognizedUnit(String)
    /// Typed unit name shared by regional variants when none fits the region.
    case ambiguousUnit(String)
    /// The substance registry doesn't know this substance.
    case unknownSubstance(SubstanceID)
    /// These substances don't measure the same thing, so one can't be restated as the other.
    case unknownEquivalent(from: SubstanceID, to: SubstanceID)
}
