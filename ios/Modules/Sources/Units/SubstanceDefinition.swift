/// A substance as described in the registry data.
public struct SubstanceDefinition: Hashable, Codable, Sendable {
    public var id: SubstanceID
    /// Grams in one milliliter: 0.789 for alcohol, so weight and volume convert.
    public var density: Double?
    /// How much one international unit of this substance is: 0.025 µg for vitamin D.
    public var perIU: Quantity?
    /// The same amount measured as another substance: sodium times 2.54 is salt.
    /// The other way round follows from the same number.
    public var equivalents: [SubstanceID: Double]

    public init(
        id: SubstanceID,
        density: Double? = nil,
        perIU: Quantity? = nil,
        equivalents: [SubstanceID: Double] = [:]
    ) {
        self.id = id
        self.density = density
        self.perIU = perIU
        self.equivalents = equivalents
    }
}

extension SubstanceDefinition {
    private enum CodingKeys: String, CodingKey {
        case id, density, perIU, equivalents
    }

    // Most substances carry only one of these keys.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(SubstanceID.self, forKey: .id)
        density = try container.decodeIfPresent(Double.self, forKey: .density)
        perIU = try container.decodeIfPresent(Quantity.self, forKey: .perIU)
        equivalents = try container.decodeIfPresent([SubstanceID: Double].self, forKey: .equivalents) ?? [:]
    }
}
