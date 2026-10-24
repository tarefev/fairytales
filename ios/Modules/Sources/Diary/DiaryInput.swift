import Foundation

/// Something the person sent: text for now, a photo or a voice note later.
///
/// It is saved before anything is asked of the server, so nothing is lost when the phone
/// is offline or the app is closed, and the day screen can show it straight away.
public struct DiaryInput: Identifiable, Hashable, Sendable {
    public enum State: String, Sendable {
        /// On its way, or waiting for a connection.
        case pending
        /// It didn't work. The person can try again.
        case failed
        /// It has turned into entries, or into an answer.
        case done
    }

    public var id: UUID
    public var createdAt: Date
    /// The day that was open when it was sent: where its food lands unless the words say otherwise.
    public var day: DiaryDay
    public var text: String
    public var state: State
    /// A short line about what went wrong, for the card.
    public var failure: String?
    /// What the model answered when the person asked something instead of logging food.
    public var answer: String?
    /// Photos sent with it, in the order they were picked.
    public var photos: [InputPhoto]

    public init(
        id: UUID = .v7(),
        createdAt: Date = Date(),
        day: DiaryDay,
        text: String,
        state: State = .pending,
        failure: String? = nil,
        answer: String? = nil,
        photos: [InputPhoto] = []
    ) {
        self.id = id
        self.createdAt = createdAt
        self.day = day
        self.text = text
        self.state = state
        self.failure = failure
        self.answer = answer
        self.photos = photos
    }

    /// Whether the day screen still has something to show for it: it is working,
    /// it failed, or it carries an answer to a question.
    public var isOnScreen: Bool {
        state != .done || answer != nil
    }
}
