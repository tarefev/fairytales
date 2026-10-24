import Diary
import Foundation
import Units

/// Turns what the model recognised into entries the diary can hold.
///
/// Everything that needs judgement happens here rather than in the model: the units are
/// read by ``QuantityParser``, and the day and time by ``TimeResolver``.
public struct DiaryDraft: Sendable {
    private let parser: QuantityParser
    private let resolver: TimeResolver

    public init(units: UnitRegistry, calendar: DayCalendar, locale: Locale = .current) {
        parser = QuantityParser(registry: units, locale: locale)
        resolver = TimeResolver(calendar: calendar)
    }

    /// - Parameters:
    ///   - openDay: the day the person is looking at, used when nothing says otherwise.
    ///   - photoTaken: when the photo came from, if there was one.
    public func entries(
        from answer: RecognizedAnswer,
        now: Date = Date(),
        openDay: DiaryDay,
        photoTaken: Date? = nil
    ) -> [FoodEntry] {
        answer.items.compactMap { item in
            entry(from: item, now: now, openDay: openDay, photoTaken: photoTaken)
        }
    }

    private func entry(from item: RecognizedItem, now: Date, openDay: DiaryDay, photoTaken: Date?) -> FoodEntry? {
        // Supplements and medicines are not food and have no table of their own yet.
        guard item.kind == .food else { return nil }
        guard let measured = measured(of: item) else { return nil }

        let when = resolver.resolve(item.when, now: now, openDay: openDay, photoTaken: photoTaken)
        return FoodEntry(
            time: when.time,
            isTimeApproximate: when.isApproximate,
            name: item.name,
            emoji: item.emoji,
            quantity: quantity(of: item) ?? measured,
            measured: measured,
            nutrients: Nutrients(
                energy: item.portion?.energy,
                protein: item.portion?.protein,
                fat: item.portion?.fat,
                carbs: item.portion?.carbs,
                fiber: item.portion?.fiber,
                water: item.portion?.water,
                caffeine: item.portion?.caffeine,
                alcohol: item.portion?.alcohol
            )
        )
    }

    /// The weight or volume of the whole portion: food comes in grams, drinks in millilitres.
    private func measured(of item: RecognizedItem) -> Quantity? {
        if let milliliters = item.milliliters, milliliters > 0 {
            return Quantity(amount: milliliters, unit: .milliliter)
        }
        if let grams = item.grams, grams > 0 {
            return Quantity(amount: grams, unit: .gram)
        }
        return nil
    }

    /// What the person said, as a quantity. Words we can't read leave the entry
    /// measured in grams or millilitres, which is always safe.
    private func quantity(of item: RecognizedItem) -> Quantity? {
        guard let text = item.quantity, let parsed = try? parser.parse(text), let unit = parsed.unit else {
            return nil
        }
        return Quantity(amount: parsed.amount, unit: unit)
    }
}
