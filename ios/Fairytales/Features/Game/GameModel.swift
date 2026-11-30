import Foundation
import Observation

/// The story on screen and the one move in flight.
@Observable
final class GameModel {
    private(set) var entries: [GameEntry] = []
    private(set) var clock = ""
    private(set) var place = ""
    private(set) var condition = ""
    private(set) var inventory: [String] = []
    private(set) var reputation: [Rumor] = []
    private(set) var pending: String?
    private(set) var isLoading = false
    var failure: String?

    let client: GameClient
    let narrator: Narrator

    init(client: GameClient) {
        self.client = client
        narrator = Narrator(client: client)
    }

    var isBusy: Bool { pending != nil || isLoading }

    /// Fetches what is new; after a long absence the world first catches up on the server.
    func refresh() async {
        guard !isBusy else { return }
        isLoading = true
        defer { isLoading = false }
        do {
            apply(try await client.open(after: entries.last?.id ?? 0))
            failure = nil
        } catch {
            failure = error.localizedDescription
        }
    }

    /// Plays the hero's move. False when it did not reach the master, so the words can go back to the field.
    @discardableResult
    func act(_ text: String) async -> Bool {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !isBusy else { return false }
        narrator.stop()
        pending = text
        defer { pending = nil }
        do {
            apply(try await client.act(text))
            failure = nil
            return true
        } catch {
            failure = error.localizedDescription
            return false
        }
    }

    private func apply(_ snapshot: GameSnapshot) {
        let known = Set(entries.map(\.id))
        let added = (snapshot.entries ?? []).filter { !known.contains($0.id) }
        narrator.arrived(added, firstOpening: entries.isEmpty)
        entries.append(contentsOf: added)
        clock = snapshot.clock
        place = snapshot.place
        condition = snapshot.condition
        inventory = snapshot.inventory ?? []
        reputation = snapshot.reputation ?? []
    }
}
