import Foundation

/// A photo the person sent with an input, already shrunk to what we keep and send.
public struct InputPhoto: Identifiable, Hashable, Sendable {
    public var id: UUID
    public var inputID: UUID
    /// The file inside the photo folder; the folder itself can move between app versions.
    public var fileName: String
    /// When the camera says it was taken, when it says anything at all.
    public var takenAt: Date?
    public var createdAt: Date

    public init(
        id: UUID = .v7(),
        inputID: UUID,
        fileName: String,
        takenAt: Date? = nil,
        createdAt: Date = Date()
    ) {
        self.id = id
        self.inputID = inputID
        self.fileName = fileName
        self.takenAt = takenAt
        self.createdAt = createdAt
    }
}
