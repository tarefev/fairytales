/// Conversions that depend on the substance, not only on the unit: sodium and salt,
/// vitamins in international units, alcohol in a drink and standard drinks.
public struct SubstanceConverter: Sendable {
    public let units: UnitRegistry
    public let substances: SubstanceRegistry

    public init(units: UnitRegistry, substances: SubstanceRegistry) {
        self.units = units
        self.substances = substances
    }

    /// The same amount measured as another substance: 1,200 mg of sodium is 3,048 mg of salt.
    public func convert(_ quantity: Quantity, from substance: SubstanceID, to other: SubstanceID) throws -> Quantity {
        let factor = try substances.factor(from: substance, to: other)
        return Quantity(amount: quantity.amount * factor, unit: quantity.unit)
    }

    /// An amount of one substance in another unit, including international units:
    /// 400 IU of vitamin D is 10 µg.
    public func convert(_ quantity: Quantity, of substance: SubstanceID, to target: UnitID) throws -> Quantity {
        try QuantityConverter(registry: units).convert(quantity, to: target, using: measures(of: substance))
    }

    /// The substance's own density and the size of its international unit,
    /// in the shape `QuantityConverter` takes.
    public func measures(of substance: SubstanceID) throws -> ProductMeasures {
        guard let definition = substances.substance(substance) else {
            throw UnitError.unknownSubstance(substance)
        }
        return ProductMeasures(
            density: definition.density,
            sizes: definition.perIU.map { [.internationalUnit: $0] } ?? [:]
        )
    }

    /// Pure alcohol in a drink: 355 ml of 5% beer is 14 g of alcohol.
    /// The strength is a share of the volume, so 0.05 means 5% ABV.
    public func alcohol(in drink: Quantity, abv: Double) throws -> Quantity {
        guard abv.isFinite, abv >= 0, abv <= 1 else {
            throw UnitError.invalidAmount("abv \(abv)")
        }
        let converter = QuantityConverter(registry: units)
        let volume = try converter.convert(drink, to: .milliliter)
        let pure = Quantity(amount: volume.amount * abv, unit: .milliliter)
        return try converter.convert(pure, to: .gram, using: measures(of: .alcohol))
    }

    /// The standard drink of a region: 14 g of alcohol in the US, 7 g in South Korea,
    /// 10 g everywhere else, as WHO counts it.
    public func standardDrink(in region: String?) -> UnitDefinition? {
        let drinks = units.units.filter { $0.context == .standardDrink }
        if let region, let local = drinks.first(where: { $0.regions.contains(region) }) {
            return local
        }
        return drinks.first { $0.regions.isEmpty }
    }
}
