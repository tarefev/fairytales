import Foundation

/// The substances the app knows, loaded from registry data: what sodium is as salt,
/// how much an international unit of a vitamin weighs, how heavy alcohol is.
///
/// Like the unit registry, it ships with the app and the server can send newer versions.
public struct SubstanceRegistry: Sendable {
    /// The registry file format this app version understands.
    public static let supportedFormat = 1

    /// Content version: grows with every change to the substance list.
    public let version: Int
    private let substancesByID: [SubstanceID: SubstanceDefinition]
    /// Every equivalence both ways, as factors from one substance to another.
    private let equivalents: [SubstanceID: [SubstanceID: Double]]

    public init(version: Int, substances: [SubstanceDefinition]) throws {
        var substancesByID: [SubstanceID: SubstanceDefinition] = [:]
        for substance in substances {
            guard substancesByID[substance.id] == nil else {
                throw UnitError.invalidRegistry("duplicate substance id \(substance.id)")
            }
            if let density = substance.density {
                guard density.isFinite, density > 0 else {
                    throw UnitError.invalidRegistry("substance \(substance.id) has a non-positive density")
                }
            }
            if let perIU = substance.perIU {
                guard perIU.amount.isFinite, perIU.amount > 0 else {
                    throw UnitError.invalidRegistry("substance \(substance.id) has a non-positive international unit")
                }
            }
            substancesByID[substance.id] = substance
        }
        var equivalents: [SubstanceID: [SubstanceID: Double]] = [:]
        for substance in substances {
            for (other, factor) in substance.equivalents.sorted(by: { $0.key.rawValue < $1.key.rawValue }) {
                guard factor.isFinite, factor > 0 else {
                    throw UnitError.invalidRegistry("equivalent \(substance.id) to \(other) has a non-positive factor")
                }
                guard other != substance.id else {
                    throw UnitError.invalidRegistry("substance \(substance.id) is equivalent to itself")
                }
                guard substancesByID[other] != nil else {
                    throw UnitError.invalidRegistry("equivalent \(other) of \(substance.id) is not a known substance")
                }
                guard equivalents[substance.id]?[other] == nil else {
                    throw UnitError.invalidRegistry("equivalent \(substance.id) to \(other) is declared twice")
                }
                equivalents[substance.id, default: [:]][other] = factor
                equivalents[other, default: [:]][substance.id] = 1 / factor
            }
        }
        self.version = version
        self.substancesByID = substancesByID
        self.equivalents = equivalents
    }

    public init(jsonData: Data) throws {
        let decoder = JSONDecoder()
        // Check the format before decoding the rest, so a newer layout fails with a clear reason.
        let format = try decoder.decode(FormatProbe.self, from: jsonData).format
        guard format == Self.supportedFormat else {
            throw UnitError.invalidRegistry("unsupported substance registry format \(format)")
        }
        let file = try decoder.decode(RegistryFile.self, from: jsonData)
        try self.init(version: file.version, substances: file.substances)
    }

    /// The registry bundled with the app.
    public static func bundled() throws -> SubstanceRegistry {
        guard let url = Bundle.module.url(forResource: "substances", withExtension: "json") else {
            throw UnitError.invalidRegistry("bundled substances.json is missing")
        }
        return try SubstanceRegistry(jsonData: Data(contentsOf: url))
    }

    public func substance(_ id: SubstanceID) -> SubstanceDefinition? {
        substancesByID[id]
    }

    /// All substances, sorted by ID for stable output.
    public var substances: [SubstanceDefinition] {
        substancesByID.values.sorted { $0.id.rawValue < $1.id.rawValue }
    }

    /// How much of `other` the same amount is: sodium to salt is 2.54.
    public func factor(from substance: SubstanceID, to other: SubstanceID) throws -> Double {
        guard substancesByID[substance] != nil else {
            throw UnitError.unknownSubstance(substance)
        }
        guard substancesByID[other] != nil else {
            throw UnitError.unknownSubstance(other)
        }
        if substance == other {
            return 1
        }
        guard let factor = equivalents[substance]?[other] else {
            throw UnitError.unknownEquivalent(from: substance, to: other)
        }
        return factor
    }
}

private struct FormatProbe: Decodable {
    var format: Int
}

private struct RegistryFile: Decodable {
    var version: Int
    var substances: [SubstanceDefinition]
}
