/// Converts quantities between units.
///
/// Within one kind, units convert by registry factors. Weight and volume convert into each other
/// with the product's density, and pieces, slices and servings with their size for the product.
public struct QuantityConverter: Sendable {
    public let registry: UnitRegistry

    public init(registry: UnitRegistry) {
        self.registry = registry
    }

    /// 2 cups → 473.2 ml; with the product's data, also 2 slices → 60 g or 1 cup of flour → 125 g.
    public func convert(_ quantity: Quantity, to target: UnitID, using product: ProductMeasures = ProductMeasures()) throws -> Quantity {
        let source = try definition(of: quantity.unit)
        let destination = try definition(of: target)
        if source.id == destination.id {
            return quantity
        }
        if source.kind == destination.kind, source.kind != .count {
            return Quantity(amount: quantity.amount * source.toBase / destination.toBase, unit: target)
        }
        guard Self.amountKinds.contains(source.kind), Self.amountKinds.contains(destination.kind) else {
            throw UnitError.incompatibleKinds(from: source.kind, to: destination.kind)
        }
        // Through grams or milliliters, bridged by density when the two sides differ.
        let base = try baseQuantity(of: quantity, using: product)
        let targetSize = try baseQuantity(of: Quantity(amount: 1, unit: target), using: product)
        var amount = base.amount
        if base.unit != targetSize.unit {
            guard let density = product.density, density.isFinite, density > 0 else {
                throw UnitError.unknownDensity
            }
            amount = base.unit == .gram ? amount / density : amount * density
        }
        return Quantity(amount: amount / targetSize.amount, unit: target)
    }

    /// The quantity in the base unit of its kind: 2 cups → 473.2 ml, 5 kJ → 1.2 kcal.
    /// A count unit has no base of its own and is measured by its size: 2 slices of 30 g → 60 g.
    public func baseQuantity(of quantity: Quantity, using product: ProductMeasures = ProductMeasures()) throws -> Quantity {
        let unit = try definition(of: quantity.unit)
        if let baseUnit = unit.kind.baseUnit {
            return Quantity(amount: quantity.amount * unit.toBase, unit: baseUnit)
        }
        let size = try size(of: unit.id, in: product)
        return Quantity(amount: quantity.amount * size.amount, unit: size.unit)
    }

    /// Kinds that tell how much of a product there is, so they convert into each other with its data.
    private static let amountKinds: Set<QuantityKind> = [.mass, .volume, .count]

    /// One piece, slice or serving of the product, in grams or milliliters.
    private func size(of id: UnitID, in product: ProductMeasures) throws -> Quantity {
        guard let size = product.sizes[id], size.amount.isFinite, size.amount > 0,
              let sizeUnit = registry.unit(size.unit), sizeUnit.kind == .mass || sizeUnit.kind == .volume,
              let baseUnit = sizeUnit.kind.baseUnit else {
            throw UnitError.unknownSize(id)
        }
        return Quantity(amount: size.amount * sizeUnit.toBase, unit: baseUnit)
    }

    private func definition(of id: UnitID) throws -> UnitDefinition {
        guard let unit = registry.unit(id) else {
            throw UnitError.unknownUnit(id)
        }
        return unit
    }
}
