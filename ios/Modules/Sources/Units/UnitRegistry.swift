import Foundation

/// The units the app knows, loaded from registry data.
///
/// The app ships a bundled registry; later the server can deliver newer versions of the same JSON.
public struct UnitRegistry: Sendable {
    /// The registry file format this app version understands. The server only sends files
    /// in a format the app declares; anything else is rejected and the bundled registry stays.
    public static let supportedFormat = 1

    /// Content version: grows with every change to the unit list.
    public let version: Int
    private let unitsByID: [UnitID: UnitDefinition]

    public init(version: Int, units: [UnitDefinition]) throws {
        var unitsByID: [UnitID: UnitDefinition] = [:]
        for unit in units {
            guard unitsByID[unit.id] == nil else {
                throw UnitError.invalidRegistry("duplicate unit id \(unit.id)")
            }
            guard unit.toBase.isFinite, unit.toBase > 0 else {
                throw UnitError.invalidRegistry("unit \(unit.id) has a non-positive factor")
            }
            guard unit.kind != .count || unit.toBase == 1 else {
                throw UnitError.invalidRegistry("count unit \(unit.id) must have factor 1")
            }
            unitsByID[unit.id] = unit
        }
        for kind in QuantityKind.allCases {
            guard let baseID = kind.baseUnit else { continue }
            guard let base = unitsByID[baseID] else {
                throw UnitError.invalidRegistry("base unit \(baseID) of \(kind) is missing")
            }
            guard base.kind == kind, base.toBase == 1 else {
                throw UnitError.invalidRegistry("base unit \(baseID) must be \(kind) with factor 1")
            }
        }
        self.version = version
        self.unitsByID = unitsByID
    }

    public init(jsonData: Data) throws {
        let decoder = JSONDecoder()
        // Check the format before decoding the rest, so a newer layout fails with a clear reason.
        let format = try decoder.decode(FormatProbe.self, from: jsonData).format
        guard format == Self.supportedFormat else {
            throw UnitError.invalidRegistry("unsupported registry format \(format)")
        }
        let file = try decoder.decode(RegistryFile.self, from: jsonData)
        try self.init(version: file.version, units: file.units)
    }

    /// The registry bundled with the app.
    public static func bundled() throws -> UnitRegistry {
        guard let url = Bundle.module.url(forResource: "units", withExtension: "json") else {
            throw UnitError.invalidRegistry("bundled units.json is missing")
        }
        return try UnitRegistry(jsonData: Data(contentsOf: url))
    }

    public func unit(_ id: UnitID) -> UnitDefinition? {
        unitsByID[id]
    }

    /// All units, sorted by ID for stable output.
    public var units: [UnitDefinition] {
        unitsByID.values.sorted { $0.id.rawValue < $1.id.rawValue }
    }

    public func units(of kind: QuantityKind) -> [UnitDefinition] {
        units.filter { $0.kind == kind }
    }
}

private struct FormatProbe: Decodable {
    var format: Int
}

private struct RegistryFile: Decodable {
    var version: Int
    var units: [UnitDefinition]
}
