/// One diary day as the screen shows it: what was eaten and what it adds up to.
///
/// Daily goals, and so "how much is left", aren't part of this yet: how they are worked out
/// is still open, so the screen holds a temporary number of its own.
public struct DaySummary: Hashable, Sendable {
    public var day: DiaryDay
    /// In the order they were eaten.
    public var entries: [FoodEntry]
    public var totals: NutrientTotals

    public init(day: DiaryDay, entries: [FoodEntry]) {
        self.day = day
        self.entries = entries
        self.totals = NutrientTotals(of: entries)
    }
}
