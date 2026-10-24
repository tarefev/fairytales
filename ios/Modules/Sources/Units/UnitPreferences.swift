import Foundation

/// How one kind of data is shown: in one unit ("72.4 kg") or in two ("150 lb 2 oz").
public enum DisplayUnit: Hashable, Sendable {
    case single(UnitID)
    /// Two units of the same kind, with a whole number of the minor unit in the major one: lb + oz, ft + in.
    case compound(major: UnitID, minor: UnitID)
}

// Stored as {"unit": "kg"} or {"major": "lb", "minor": "oz"}: a shape any platform
// reads as is, without Swift's conventions for enums.
extension DisplayUnit: Codable {
    private enum CodingKeys: String, CodingKey {
        case unit, major, minor
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        if let unit = try container.decodeIfPresent(UnitID.self, forKey: .unit) {
            self = .single(unit)
        } else {
            self = try .compound(
                major: container.decode(UnitID.self, forKey: .major),
                minor: container.decode(UnitID.self, forKey: .minor)
            )
        }
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .single(let unit):
            try container.encode(unit, forKey: .unit)
        case .compound(let major, let minor):
            try container.encode(major, forKey: .major)
            try container.encode(minor, forKey: .minor)
        }
    }
}

public enum SodiumDisplay: String, Hashable, Codable, Sendable {
    /// "Sodium 1,200 mg", as on US labels.
    case sodium
    /// "Salt 3 g", as on Japanese labels; salt = sodium × 2.54.
    case salt
}

public enum AlcoholDisplay: String, Hashable, Codable, Sendable {
    /// Grams of pure alcohol.
    case grams
    /// Standard drinks as defined in the person's country: 14 g of alcohol in the US, 10 g by WHO.
    case standardDrinks = "standard_drinks"
}

/// Units the person picked in the Health app, mapped to registry IDs by the app.
/// The module doesn't use HealthKit: the app reads the units from Health and fills this in.
public struct HealthUnitPreferences: Hashable, Sendable {
    public var bodyWeight: UnitID?
    public var height: UnitID?
    public var energy: UnitID?

    public init(bodyWeight: UnitID? = nil, height: UnitID? = nil, energy: UnitID? = nil) {
        self.bodyWeight = bodyWeight
        self.height = height
        self.energy = energy
    }
}

/// Which units a person sees, per kind of data.
///
/// Built in three layers, each winning over the one before:
/// 1. the measurement system and region from the iPhone's settings;
/// 2. units picked in the Health app, for body weight, height and energy;
/// 3. the person's own choices in the app, ``Overrides``.
///
/// Only the person's own choices are stored. Everything else is worked out anew,
/// so the units follow the iPhone and Health until the person picks their own.
public struct UnitPreferences: Hashable, Sendable {
    public var bodyWeight: DisplayUnit
    public var height: DisplayUnit
    /// Waist, hips and other body measurements.
    public var circumference: UnitID
    public var foodWeight: UnitID
    public var liquid: UnitID
    public var energy: UnitID
    public var sodium: SodiumDisplay
    public var alcohol: AlcoholDisplay

    /// A person's own choices. `nil` means automatic: the unit follows the iPhone and Health.
    public struct Overrides: Hashable, Sendable {
        public var bodyWeight: DisplayUnit?
        public var height: DisplayUnit?
        public var circumference: UnitID?
        public var foodWeight: UnitID?
        public var liquid: UnitID?
        public var energy: UnitID?
        public var sodium: SodiumDisplay?
        public var alcohol: AlcoholDisplay?

        public init(
            bodyWeight: DisplayUnit? = nil,
            height: DisplayUnit? = nil,
            circumference: UnitID? = nil,
            foodWeight: UnitID? = nil,
            liquid: UnitID? = nil,
            energy: UnitID? = nil,
            sodium: SodiumDisplay? = nil,
            alcohol: AlcoholDisplay? = nil
        ) {
            self.bodyWeight = bodyWeight
            self.height = height
            self.circumference = circumference
            self.foodWeight = foodWeight
            self.liquid = liquid
            self.energy = energy
            self.sodium = sodium
            self.alcohol = alcohol
        }
    }
}

extension UnitPreferences {
    /// Units for a person with these iPhone settings, Health units and own choices.
    ///
    /// A unit from Health or from the person's choices is skipped, and the layer below is used,
    /// when it doesn't fit its data: the registry doesn't know it (yet), it is for labels only,
    /// it is of another kind, or two units don't pair up, as in oz + lb.
    public init(
        locale: Locale,
        health: HealthUnitPreferences = HealthUnitPreferences(),
        overrides: Overrides = Overrides(),
        registry: UnitRegistry
    ) {
        // The measurement system can be changed in Settings apart from the region.
        self = locale.measurementSystem == .us ? Self.usCustomary : Self.metric
        if locale.region?.identifier == "JP" {
            sodium = .salt
            alcohol = .grams
        }

        if let unit = health.bodyWeight {
            // Pounds come with ounces, as body weight is shown in the US.
            let display: DisplayUnit = unit == "lb" ? .compound(major: "lb", minor: "oz") : .single(unit)
            if registry.canShow(.mass, in: display) {
                bodyWeight = display
            }
        }
        if let unit = health.height {
            let isImperial = unit == "ft" || unit == "in"
            let display: DisplayUnit = isImperial ? .compound(major: "ft", minor: "in") : .single(unit)
            if registry.canShow(.length, in: display) {
                height = display
                // Height and body measurements are one choice.
                circumference = isImperial ? "in" : .centimeter
            }
        }
        if let unit = health.energy, registry.canShow(.energy, in: .single(unit)) {
            energy = unit
        }

        if let display = overrides.bodyWeight, registry.canShow(.mass, in: display) {
            bodyWeight = display
        }
        if let display = overrides.height, registry.canShow(.length, in: display) {
            height = display
        }
        if let unit = overrides.circumference, registry.canShow(.length, in: .single(unit)) {
            circumference = unit
        }
        if let unit = overrides.foodWeight, registry.canShow(.mass, in: .single(unit)) {
            foodWeight = unit
        }
        if let unit = overrides.liquid, registry.canShow(.volume, in: .single(unit)) {
            liquid = unit
        }
        if let unit = overrides.energy, registry.canShow(.energy, in: .single(unit)) {
            energy = unit
        }
        if let sodium = overrides.sodium {
            self.sodium = sodium
        }
        if let alcohol = overrides.alcohol {
            self.alcohol = alcohol
        }
    }

    private static let usCustomary = UnitPreferences(
        bodyWeight: .compound(major: "lb", minor: "oz"),
        height: .compound(major: "ft", minor: "in"),
        circumference: "in",
        foodWeight: "oz",
        liquid: "fl_oz_us",
        energy: .kilocalorie,
        sodium: .sodium,
        alcohol: .standardDrinks
    )

    /// Also used with the UK system: its stones aren't supported yet.
    private static let metric = UnitPreferences(
        bodyWeight: .single("kg"),
        height: .single(.centimeter),
        circumference: .centimeter,
        foodWeight: .gram,
        liquid: .milliliter,
        energy: .kilocalorie,
        sodium: .sodium,
        alcohol: .standardDrinks
    )
}

extension UnitPreferences.Overrides: Codable {
    private enum CodingKeys: String, CodingKey {
        case bodyWeight, height, circumference, foodWeight, liquid, energy, sodium, alcohol
    }

    // Choices are synced between devices, so a value that a newer version wrote and this one
    // can't read turns back to automatic instead of losing all the other choices.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        bodyWeight = try? container.decodeIfPresent(DisplayUnit.self, forKey: .bodyWeight)
        height = try? container.decodeIfPresent(DisplayUnit.self, forKey: .height)
        circumference = try? container.decodeIfPresent(UnitID.self, forKey: .circumference)
        foodWeight = try? container.decodeIfPresent(UnitID.self, forKey: .foodWeight)
        liquid = try? container.decodeIfPresent(UnitID.self, forKey: .liquid)
        energy = try? container.decodeIfPresent(UnitID.self, forKey: .energy)
        sodium = try? container.decodeIfPresent(SodiumDisplay.self, forKey: .sodium)
        alcohol = try? container.decodeIfPresent(AlcoholDisplay.self, forKey: .alcohol)
    }
}

extension UnitRegistry {
    /// Whether amounts of `kind` can be shown this way: every unit is known, of that kind
    /// and for general use, and two units pair up.
    fileprivate func canShow(_ kind: QuantityKind, in display: DisplayUnit) -> Bool {
        switch display {
        case .single(let id):
            return generalUnit(id, of: kind) != nil
        case .compound(let major, let minor):
            guard let majorUnit = generalUnit(major, of: kind), let minorUnit = generalUnit(minor, of: kind) else {
                return false
            }
            return majorUnit.formsCompound(with: minorUnit)
        }
    }

    private func generalUnit(_ id: UnitID, of kind: QuantityKind) -> UnitDefinition? {
        guard let unit = self.unit(id), unit.kind == kind, unit.context == nil else {
            return nil
        }
        return unit
    }
}
