import Foundation

/// Turns quantities into display text: rounding, kitchen fractions, and symbols or names by region.
public struct QuantityFormatter: Sendable {
    public enum Style: Sendable {
        /// "250 g", "1 ½ cups", "250 cal"
        case short
        /// "250 grams", "1 ½ cups", "250 calories"
        case long
    }

    public let registry: UnitRegistry
    /// Formats numbers and picks region-specific names: "cal" in `en_US`, "kcal" in `en_SG`.
    public let locale: Locale

    public init(registry: UnitRegistry, locale: Locale) {
        self.registry = registry
        self.locale = locale
    }

    public func string(for quantity: Quantity, style: Style = .short) throws -> String {
        let unit = try definition(of: quantity.unit)
        let number = format(quantity.amount, as: unit)
        return "\(number.text) \(label(for: unit, singular: number.isSingular, style: style))"
    }

    /// A quantity in the unit a person prefers for this kind of data: 68.1 kg as "150 lb 2 oz".
    public func string(for quantity: Quantity, in display: DisplayUnit, style: Style = .short) throws -> String {
        switch display {
        case .single(let unit):
            try string(for: QuantityConverter(registry: registry).convert(quantity, to: unit), style: style)
        case .compound(let major, let minor):
            try string(for: quantity, major: major, minor: minor, style: style)
        }
    }

    /// Two-unit form for body weight and height: "150 lb 2 oz", "5 ft 11 in".
    /// The minor part is rounded to whole units, and parts that come out as zero are left out.
    public func string(for quantity: Quantity, major: UnitID, minor: UnitID, style: Style = .short) throws -> String {
        let majorUnit = try definition(of: major)
        let minorUnit = try definition(of: minor)
        guard majorUnit.formsCompound(with: minorUnit) else {
            throw UnitError.invalidCompound(major: major, minor: minor)
        }
        let minorPerMajor = (majorUnit.toBase / minorUnit.toBase).rounded()
        let totalMinor = try QuantityConverter(registry: registry)
            .convert(quantity, to: minor).amount
            .rounded(.toNearestOrAwayFromZero)
        let majorCount = (totalMinor / minorPerMajor).rounded(.down)
        let minorCount = totalMinor - majorCount * minorPerMajor

        var parts: [String] = []
        if majorCount != 0 {
            parts.append("\(wholeNumber(majorCount)) \(label(for: majorUnit, singular: majorCount == 1, style: style))")
        }
        if minorCount != 0 || parts.isEmpty {
            parts.append("\(wholeNumber(minorCount)) \(label(for: minorUnit, singular: minorCount == 1, style: style))")
        }
        return parts.joined(separator: " ")
    }

    private struct FormattedNumber {
        var text: String
        var isSingular: Bool
    }

    private func format(_ amount: Double, as unit: UnitDefinition) -> FormattedNumber {
        if unit.fractions, let fraction = KitchenFraction(amount) {
            var parts: [String] = []
            if fraction.whole > 0 || fraction.glyph == nil {
                parts.append(wholeNumber(Double(fraction.whole)))
            }
            if let glyph = fraction.glyph {
                parts.append(glyph)
            }
            // Recipe style: "½ cup" and "1 cup", but "1 ½ cups" and "0 cups".
            return FormattedNumber(text: parts.joined(separator: " "), isSingular: fraction.value > 0 && fraction.value <= 1)
        }
        let decimals = unit.rounding.decimals(for: amount)
        let rounded = amount.rounded(toPlaces: decimals)
        let text = rounded.formatted(.number.precision(.fractionLength(0...decimals)).locale(locale))
        return FormattedNumber(text: text, isSingular: rounded == 1)
    }

    private func wholeNumber(_ value: Double) -> String {
        value.formatted(.number.precision(.fractionLength(0)).locale(locale))
    }

    private func label(for unit: UnitDefinition, singular: Bool, style: Style) -> String {
        let override = locale.region.flatMap { unit.display[$0.identifier] }
        switch style {
        case .short:
            let symbol = override?.symbol ?? unit.symbol
            if singular {
                return symbol
            }
            if let plural = override?.symbolPlural {
                return plural
            }
            // A region-specific symbol without its own plural is invariant: "250 cal".
            return override?.symbol == nil ? unit.symbolPlural ?? symbol : symbol
        case .long:
            let names = override?.names ?? unit.names
            return singular ? names.one : names.other
        }
    }

    private func definition(of id: UnitID) throws -> UnitDefinition {
        guard let unit = registry.unit(id) else {
            throw UnitError.unknownUnit(id)
        }
        return unit
    }
}

extension Double {
    fileprivate func rounded(toPlaces places: Int) -> Double {
        let scale = pow(10, Double(places))
        return (self * scale).rounded(.toNearestOrAwayFromZero) / scale
    }
}
