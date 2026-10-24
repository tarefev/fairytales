/// What one entry gives, in the base units the app stores: kilocalories, grams, milliliters,
/// milligrams. `nil` means unknown, 0 means zero; in totals unknown counts as zero.
public struct Nutrients: Hashable, Sendable {
    /// Kilocalories.
    public var energy: Double?
    /// Grams.
    public var protein: Double?
    /// Grams.
    public var fat: Double?
    /// Grams.
    public var carbs: Double?
    /// Grams.
    public var fiber: Double?
    /// Milliliters this drink or food adds to hydration.
    public var water: Double?
    /// Milligrams.
    public var caffeine: Double?
    /// Grams of pure alcohol.
    public var alcohol: Double?

    public init(
        energy: Double? = nil,
        protein: Double? = nil,
        fat: Double? = nil,
        carbs: Double? = nil,
        fiber: Double? = nil,
        water: Double? = nil,
        caffeine: Double? = nil,
        alcohol: Double? = nil
    ) {
        self.energy = energy
        self.protein = protein
        self.fat = fat
        self.carbs = carbs
        self.fiber = fiber
        self.water = water
        self.caffeine = caffeine
        self.alcohol = alcohol
    }
}

/// Nutrients added up over several entries. Unknown values counted as zero, so every number is known.
public struct NutrientTotals: Hashable, Sendable {
    public var energy: Double = 0
    public var protein: Double = 0
    public var fat: Double = 0
    public var carbs: Double = 0
    public var fiber: Double = 0
    public var water: Double = 0
    public var caffeine: Double = 0
    public var alcohol: Double = 0

    public init() {}

    public init(of entries: some Sequence<FoodEntry>) {
        for entry in entries {
            add(entry.nutrients)
        }
    }

    public mutating func add(_ nutrients: Nutrients) {
        energy += nutrients.energy ?? 0
        protein += nutrients.protein ?? 0
        fat += nutrients.fat ?? 0
        carbs += nutrients.carbs ?? 0
        fiber += nutrients.fiber ?? 0
        water += nutrients.water ?? 0
        caffeine += nutrients.caffeine ?? 0
        alcohol += nutrients.alcohol ?? 0
    }
}
