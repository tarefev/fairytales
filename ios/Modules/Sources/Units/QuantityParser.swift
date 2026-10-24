import Foundation

/// What was typed into a quantity field.
public struct ParsedQuantity: Hashable, Sendable {
    public var amount: Double
    /// `nil` when only a number was typed: the field keeps its current unit.
    public var unit: UnitID?

    public init(amount: Double, unit: UnitID?) {
        self.amount = amount
        self.unit = unit
    }
}

/// Reads what a person types into a quantity field: "1 1/2 cups", "8oz", "250 g", or unit first
/// as in Japanese recipes, "大さじ2". Free text like "a bowl of rice" is left to the AI.
public struct QuantityParser: Sendable {
    public let registry: UnitRegistry
    /// Decides the decimal separator and which regional unit a shared name means:
    /// "cup" is `cup_us` in `en_US`, `cup_jp` in `en_JP` and `cup_metric` elsewhere.
    public let locale: Locale
    private let unitsByName: [String: [UnitDefinition]]

    public init(registry: UnitRegistry, locale: Locale) {
        self.registry = registry
        self.locale = locale
        var unitsByName: [String: [UnitDefinition]] = [:]
        // Label units exist only for reading nutrition labels, never for typed input.
        for unit in registry.units where unit.context == nil {
            let names = [unit.symbol, unit.symbolPlural, unit.names.one, unit.names.other].compactMap { $0 } + unit.aliases
            for name in Set(names.map(Self.normalizedName)) {
                unitsByName[name, default: []].append(unit)
            }
        }
        self.unitsByName = unitsByName
    }

    public func parse(_ text: String) throws -> ParsedQuantity {
        let input = Self.normalizedWhitespace(text)
        guard let first = input.first, first != "-", first != "−" else {
            throw UnitError.invalidAmount(text)
        }
        if let (amount, rest) = try leadingAmount(input[...]) {
            let unitName = rest.trimmingCharacters(in: .whitespaces)
            return ParsedQuantity(amount: amount, unit: unitName.isEmpty ? nil : try unit(named: unitName))
        }
        // Unit first: the amount starts at the first place from which the rest reads as one.
        for index in input.indices where Self.startsAmount(input[index]) {
            guard let (amount, rest) = try leadingAmount(input[index...]),
                  rest.trimmingCharacters(in: .whitespaces).isEmpty else { continue }
            let unitName = input[..<index].trimmingCharacters(in: .whitespaces)
            return ParsedQuantity(amount: amount, unit: try unit(named: unitName))
        }
        throw UnitError.invalidAmount(text)
    }

    /// An amount at the start of `text` and what follows it; `nil` if `text` doesn't start with one.
    /// Reads "2", "2.5", "1,500", "3/4", "½", "1 1/2", "1-1/2", "1½" and "1 ½".
    private func leadingAmount(_ text: Substring) throws -> (Double, Substring)? {
        guard let first = text.first else { return nil }
        if let fraction = Self.vulgarFractionValue(first) {
            return (fraction, text.dropFirst())
        }
        guard Self.isDigit(first) else { return nil }

        var token = text.prefix { Self.isDigit($0) || $0 == "." || $0 == "," }
        // A separator right before the unit belongs to the text, not the number: "2. cups".
        while let last = token.last, last == "." || last == "," {
            token = token.dropLast()
        }
        let rest = text[token.endIndex...]
        guard token.allSatisfy(Self.isDigit), let whole = Double(token) else {
            guard let value = decimalValue(token) else {
                throw UnitError.invalidAmount(String(text))
            }
            return (value, rest)
        }

        if let (denominator, afterFraction) = try Self.denominator(afterSlashIn: rest) {
            return (whole / denominator, afterFraction)
        }
        if let separator = rest.first, separator == " " || separator == "-" {
            let afterSeparator = rest.dropFirst()
            let numeratorDigits = afterSeparator.prefix(while: Self.isDigit)
            if let numerator = Double(numeratorDigits),
               let (denominator, afterFraction) = try Self.denominator(afterSlashIn: afterSeparator.dropFirst(numeratorDigits.count)) {
                return (whole + numerator / denominator, afterFraction)
            }
        }
        let afterSpace = rest.first == " " ? rest.dropFirst() : rest
        if let next = afterSpace.first, let fraction = Self.vulgarFractionValue(next) {
            return (whole + fraction, afterSpace.dropFirst())
        }
        return (whole, rest)
    }

    /// Reads "2.5", "1,5", "1,500", "1,234.5" and the Indian "1,00,000". A comma or dot that fits
    /// a digit-grouping pattern and isn't the locale's decimal separator groups digits; a single
    /// one otherwise is decimal. With both, the rightmost one is decimal.
    private func decimalValue(_ token: Substring) -> Double? {
        let decimalSeparator: Character = locale.decimalSeparator == "," ? "," : "."
        let separators = Set(token.filter { $0 == "." || $0 == "," })
        let normalized: String
        switch separators.count {
        case 0:
            normalized = String(token)
        case 1:
            let separator = separators.first!
            if separator != decimalSeparator, Self.isGrouped(token, by: separator) {
                normalized = String(token.filter { $0 != separator })
            } else if token.filter({ $0 == separator }).count == 1 {
                normalized = String(token.map { $0 == separator ? "." : $0 })
            } else {
                return nil
            }
        default:
            let decimal: Character = token.lastIndex(of: ".")! > token.lastIndex(of: ",")! ? "." : ","
            let grouping: Character = decimal == "." ? "," : "."
            let parts = token.split(separator: decimal, omittingEmptySubsequences: false)
            guard parts.count == 2, Self.isGrouped(parts[0], by: grouping) else { return nil }
            normalized = String(parts[0].filter { $0 != grouping }) + "." + parts[1]
        }
        return Double(normalized)
    }

    private func unit(named name: String) throws -> UnitID {
        let candidates = unitsByName[Self.normalizedName(name)] ?? []
        guard !candidates.isEmpty else {
            throw UnitError.unrecognizedUnit(name)
        }
        if candidates.count == 1 {
            return candidates[0].id
        }
        if let region = locale.region?.identifier,
           let regional = candidates.first(where: { $0.regions.contains(region) }) {
            return regional.id
        }
        let defaults = candidates.filter(\.regions.isEmpty)
        guard defaults.count == 1 else {
            throw UnitError.ambiguousUnit(name)
        }
        return defaults[0].id
    }

    /// The denominator in "/4" at the start of `text` and what follows it.
    private static func denominator(afterSlashIn text: Substring) throws -> (Double, Substring)? {
        guard text.first == "/" else { return nil }
        let digits = text.dropFirst().prefix(while: isDigit)
        guard let denominator = Double(digits), denominator > 0 else {
            throw UnitError.invalidAmount(String(text))
        }
        return (denominator, text.dropFirst(1 + digits.count))
    }

    /// "1,500", "12,345,678", or the Indian "1,00,000": after the first group, groups of three,
    /// or groups of two before a final group of three.
    private static func isGrouped(_ token: Substring, by separator: Character) -> Bool {
        let groups = token.split(separator: separator, omittingEmptySubsequences: false)
        guard groups.count > 1, (1...3).contains(groups[0].count), groups.last?.count == 3 else {
            return false
        }
        let middle = groups.dropFirst().dropLast()
        return middle.allSatisfy { $0.count == 3 } || middle.allSatisfy { $0.count == 2 }
    }

    private static func isDigit(_ character: Character) -> Bool {
        character >= "0" && character <= "9"
    }

    /// "½" → 0.5, "⅓" → 0.333…; `nil` for anything else.
    private static func vulgarFractionValue(_ character: Character) -> Double? {
        guard character.unicodeScalars.count == 1,
              let scalar = character.unicodeScalars.first,
              scalar.properties.numericType == .numeric,
              let value = scalar.properties.numericValue,
              value > 0, value < 1 else { return nil }
        return value
    }

    private static func startsAmount(_ character: Character) -> Bool {
        isDigit(character) || vulgarFractionValue(character) != nil
    }

    /// Any run of whitespace, including non-breaking and thin spaces, becomes one plain space.
    private static func normalizedWhitespace(_ text: String) -> String {
        text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    /// Case and a trailing period don't matter: "Tbsp." matches "tbsp".
    private static func normalizedName(_ name: String) -> String {
        var name = normalizedWhitespace(name).lowercased()
        if name.count > 1, name.hasSuffix(".") {
            name.removeLast()
        }
        return name
    }
}
