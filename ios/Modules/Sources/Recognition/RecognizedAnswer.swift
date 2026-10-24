import Diary
import Foundation

/// What the server made of one input. The shape is fixed by `docs/recognition.md`;
/// anything this version doesn't understand is skipped rather than treated as a failure.
public struct RecognizedAnswer: Sendable, Hashable {
    public enum Kind: String, Sendable {
        case food
        case question
        case nothing
    }

    public var kind: Kind
    public var items: [RecognizedItem]
    /// Set when the person asked something instead of logging food.
    public var answer: RecognizedReply?

    public init(kind: Kind, items: [RecognizedItem], answer: RecognizedReply? = nil) {
        self.kind = kind
        self.items = items
        self.answer = answer
    }
}

public struct RecognizedReply: Sendable, Hashable, Decodable {
    public var text: String
    /// False when the model couldn't make out something the answer depends on.
    public var confident: Bool
}

public struct RecognizedItem: Sendable, Hashable {
    public enum Kind: String, Sendable {
        /// Something eaten or drunk.
        case food
        /// A supplement or a medicine: never counted as calories.
        case med
    }

    public var kind: Kind
    public var name: String
    public var emoji: String?
    /// Groups the same food across days: "latte/oat".
    public var key: String?
    /// What the person said, in words: "2 slices", "250 g".
    public var quantity: String?
    public var grams: Double?
    public var milliliters: Double?
    public var portion: RecognizedNutrients?
    /// The dose of a supplement or medicine: "2000 IU".
    public var dose: String?
    public var when: SpokenTime
}

public struct RecognizedNutrients: Sendable, Hashable, Decodable {
    public var energy: Double?
    public var protein: Double?
    public var fat: Double?
    public var carbs: Double?
    public var fiber: Double?
    public var water: Double?
    public var caffeine: Double?
    public var alcohol: Double?
}

extension RecognizedAnswer: Decodable {
    private enum CodingKeys: String, CodingKey {
        case kind, items, answer
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let name = try container.decodeIfPresent(String.self, forKey: .kind)
        kind = name.flatMap(Kind.init(rawValue:)) ?? .nothing
        // An item of a kind this version doesn't know is skipped, so the server can
        // start returning new ones without breaking apps already on phones.
        items = try container.decodeIfPresent([SkippableItem].self, forKey: .items)?.compactMap(\.item) ?? []
        answer = try? container.decodeIfPresent(RecognizedReply.self, forKey: .answer)
    }
}

extension RecognizedItem: Decodable {
    private enum CodingKeys: String, CodingKey {
        case type, name, emoji, key, quantity, grams, milliliters, portion, dose, when
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        guard let type = try container.decodeIfPresent(String.self, forKey: .type).flatMap(Kind.init(rawValue:)) else {
            throw DecodingError.dataCorruptedError(forKey: .type, in: container, debugDescription: "unknown item type")
        }
        kind = type
        name = try container.decode(String.self, forKey: .name)
        emoji = try container.decodeIfPresent(String.self, forKey: .emoji)
        key = try container.decodeIfPresent(String.self, forKey: .key)
        quantity = try container.decodeIfPresent(String.self, forKey: .quantity)
        grams = try container.decodeIfPresent(Double.self, forKey: .grams)
        milliliters = try container.decodeIfPresent(Double.self, forKey: .milliliters)
        portion = try container.decodeIfPresent(RecognizedNutrients.self, forKey: .portion)
        dose = try container.decodeIfPresent(String.self, forKey: .dose)
        when = try container.decodeIfPresent(SpokenTime.self, forKey: .when) ?? .unspoken
    }
}

/// One member of the list: when it doesn't fit what this version knows, it is left out
/// instead of failing the whole answer.
private struct SkippableItem: Decodable {
    var item: RecognizedItem?

    init(from decoder: any Decoder) throws {
        item = try? RecognizedItem(from: decoder)
    }
}
