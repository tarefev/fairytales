import Foundation

/// Where the photos a person sends are kept: a folder of small JPEGs beside the diary.
public struct PhotoStore: Sendable {
    public let directory: URL

    /// Creates the folder if it isn't there yet.
    public init(directory: URL) throws {
        self.directory = directory
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    /// Writes the photo and returns the name to keep in the database.
    public func save(_ jpeg: Data, id: UUID = .v7()) throws -> String {
        let name = "\(id.uuidString.lowercased()).jpg"
        try jpeg.write(to: directory.appending(path: name), options: .atomic)
        return name
    }

    public func url(of fileName: String) -> URL {
        directory.appending(path: fileName)
    }

    public func data(of fileName: String) -> Data? {
        try? Data(contentsOf: url(of: fileName))
    }

    public func delete(_ fileName: String) {
        try? FileManager.default.removeItem(at: url(of: fileName))
    }
}
