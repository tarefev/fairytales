import Foundation
import Testing
import Units

struct UnitPreferencesTests {
    let registry: UnitRegistry

    init() throws {
        registry = try UnitRegistry.bundled()
    }

    private func preferences(
        _ locale: Locale,
        health: HealthUnitPreferences = HealthUnitPreferences(),
        overrides: UnitPreferences.Overrides = UnitPreferences.Overrides()
    ) -> UnitPreferences {
        UnitPreferences(locale: locale, health: health, overrides: overrides, registry: registry)
    }

    private func locale(_ identifier: String, measurementSystem: Locale.MeasurementSystem) -> Locale {
        var components = Locale.Components(identifier: identifier)
        components.measurementSystem = measurementSystem
        return Locale(components: components)
    }

    @Test func usDefaults() {
        let preferences = preferences(Locale(identifier: "en_US"))
        #expect(preferences.bodyWeight == .compound(major: "lb", minor: "oz"))
        #expect(preferences.height == .compound(major: "ft", minor: "in"))
        #expect(preferences.circumference == "in")
        #expect(preferences.foodWeight == "oz")
        #expect(preferences.liquid == "fl_oz_us")
        #expect(preferences.energy == "kcal")
        #expect(preferences.sodium == .sodium)
        #expect(preferences.alcohol == .standardDrinks)
    }

    @Test(arguments: ["en_SG", "en_IN", "en_KR", "en_GB"])
    func metricDefaults(identifier: String) {
        let preferences = preferences(Locale(identifier: identifier))
        #expect(preferences.bodyWeight == .single("kg"))
        #expect(preferences.height == .single("cm"))
        #expect(preferences.circumference == "cm")
        #expect(preferences.foodWeight == "g")
        #expect(preferences.liquid == "ml")
        #expect(preferences.energy == "kcal")
        #expect(preferences.sodium == .sodium)
        #expect(preferences.alcohol == .standardDrinks)
    }

    @Test func japanShowsSaltAndAlcoholInGrams() {
        let preferences = preferences(Locale(identifier: "en_JP"))
        #expect(preferences.foodWeight == "g")
        #expect(preferences.sodium == .salt)
        #expect(preferences.alcohol == .grams)
    }

    @Test func measurementSystemFromSettingsWinsOverRegion() {
        let singapore = preferences(locale("en_SG", measurementSystem: .us))
        #expect(singapore.bodyWeight == .compound(major: "lb", minor: "oz"))
        #expect(singapore.foodWeight == "oz")

        let unitedStates = preferences(locale("en_US", measurementSystem: .metric))
        #expect(unitedStates.bodyWeight == .single("kg"))
        #expect(unitedStates.liquid == "ml")

        // Sodium and alcohol follow the region, not the measurement system.
        let japan = preferences(locale("en_JP", measurementSystem: .us))
        #expect(japan.foodWeight == "oz")
        #expect(japan.sodium == .salt)
    }

    @Test func healthUnitsWinOverDefaults() {
        let health = HealthUnitPreferences(bodyWeight: "kg", height: .centimeter, energy: "kj")
        let preferences = preferences(Locale(identifier: "en_US"), health: health)
        #expect(preferences.bodyWeight == .single("kg"))
        #expect(preferences.height == .single("cm"))
        #expect(preferences.circumference == "cm")
        #expect(preferences.energy == "kj")
        // Health has no say on food and drinks.
        #expect(preferences.foodWeight == "oz")
        #expect(preferences.liquid == "fl_oz_us")
    }

    @Test(arguments: ["ft", "in"])
    func poundsAndFeetFromHealthUseTwoUnits(heightUnit: String) {
        let health = HealthUnitPreferences(bodyWeight: "lb", height: UnitID(rawValue: heightUnit))
        let preferences = preferences(Locale(identifier: "en_SG"), health: health)
        #expect(preferences.bodyWeight == .compound(major: "lb", minor: "oz"))
        #expect(preferences.height == .compound(major: "ft", minor: "in"))
        #expect(preferences.circumference == "in")
    }

    @Test func healthUnitsThatDontFitAreSkipped() {
        // Stones aren't in the registry yet; kilograms can't measure height; millilitres aren't energy.
        let health = HealthUnitPreferences(bodyWeight: "st", height: "kg", energy: .milliliter)
        #expect(preferences(Locale(identifier: "en_US"), health: health) == preferences(Locale(identifier: "en_US")))
    }

    @Test func ownChoicesWinOverHealthAndDefaults() {
        let health = HealthUnitPreferences(bodyWeight: "kg")
        let overrides = UnitPreferences.Overrides(bodyWeight: .single("lb"), foodWeight: .gram, sodium: .salt, alcohol: .grams)
        let preferences = preferences(Locale(identifier: "en_US"), health: health, overrides: overrides)
        #expect(preferences.bodyWeight == .single("lb"))
        #expect(preferences.foodWeight == "g")
        #expect(preferences.sodium == .salt)
        #expect(preferences.alcohol == .grams)
        #expect(preferences.liquid == "fl_oz_us")
        #expect(preferences.height == .compound(major: "ft", minor: "in"))
    }

    @Test func ownChoicesThatDontFitAreSkipped() {
        let overrides = UnitPreferences.Overrides(
            bodyWeight: .compound(major: "kg", minor: "lb"),
            height: .compound(major: "in", minor: "ft"),
            circumference: "stone",
            foodWeight: "oz_label",
            liquid: "cup_us_label",
            energy: .gram
        )
        #expect(preferences(Locale(identifier: "en_SG"), overrides: overrides) == preferences(Locale(identifier: "en_SG")))
    }

    @Test(arguments: ["en_US", "en_SG", "en_JP", "en_IN", "en_KR", "en_GB"])
    func defaultsUseGeneralUnitsOfTheRightKind(identifier: String) {
        let preferences = preferences(Locale(identifier: identifier))
        let fields: [(DisplayUnit, QuantityKind)] = [
            (preferences.bodyWeight, .mass),
            (preferences.height, .length),
            (.single(preferences.circumference), .length),
            (.single(preferences.foodWeight), .mass),
            (.single(preferences.liquid), .volume),
            (.single(preferences.energy), .energy),
        ]
        for (display, kind) in fields {
            let ids: [UnitID] = switch display {
            case .single(let id): [id]
            case .compound(let major, let minor): [major, minor]
            }
            for id in ids {
                let unit = registry.unit(id)
                #expect(unit?.kind == kind, "\(id)")
                #expect(unit != nil && unit?.context == nil, "\(id)")
            }
        }
    }

    @Test func ownChoicesAreStoredInAPlainShape() throws {
        let overrides = UnitPreferences.Overrides(
            bodyWeight: .compound(major: "lb", minor: "oz"),
            height: .single(.centimeter),
            alcohol: .standardDrinks
        )
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        let json = try #require(String(data: encoder.encode(overrides), encoding: .utf8))
        #expect(json == #"{"alcohol":"standard_drinks","bodyWeight":{"major":"lb","minor":"oz"},"height":{"unit":"cm"}}"#)
        #expect(try JSONDecoder().decode(UnitPreferences.Overrides.self, from: Data(json.utf8)) == overrides)
    }

    @Test func choicesThisVersionCantReadTurnBackToAutomatic() throws {
        let json = #"{"alcohol":"units","bodyWeight":{"units":["st","lb"]},"foodWeight":"g"}"#
        let overrides = try JSONDecoder().decode(UnitPreferences.Overrides.self, from: Data(json.utf8))
        #expect(overrides == UnitPreferences.Overrides(foodWeight: .gram))
    }

    @Test func quantitiesShowInPreferredUnits() throws {
        let us = preferences(Locale(identifier: "en_US"))
        let usFormatter = QuantityFormatter(registry: registry, locale: Locale(identifier: "en_US"))
        #expect(try usFormatter.string(for: Quantity(amount: 68.1, unit: "kg"), in: us.bodyWeight) == "150 lb 2 oz")
        #expect(try usFormatter.string(for: Quantity(amount: 180, unit: .centimeter), in: us.height) == "5 ft 11 in")
        #expect(try usFormatter.string(for: Quantity(amount: 330, unit: .milliliter), in: .single(us.liquid)) == "11.2 fl oz")

        let singapore = preferences(Locale(identifier: "en_SG"))
        let singaporeFormatter = QuantityFormatter(registry: registry, locale: Locale(identifier: "en_SG"))
        #expect(try singaporeFormatter.string(for: Quantity(amount: 150, unit: "lb"), in: singapore.bodyWeight) == "68 kg")
        #expect(try singaporeFormatter.string(for: Quantity(amount: 71, unit: "in"), in: singapore.height) == "180 cm")
    }
}
