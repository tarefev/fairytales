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
    private(set) var pending: String?
    private(set) var isLoading = false
    var failure: String?

    private let client: GameClient

    init(client: GameClient) {
        self.client = client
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

    func act(_ text: String) async {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !isBusy else { return }
        pending = text
        defer { pending = nil }
        do {
            apply(try await client.act(text))
            failure = nil
        } catch {
            failure = error.localizedDescription
        }
    }

    private func apply(_ snapshot: GameSnapshot) {
        let known = Set(entries.map(\.id))
        entries.append(contentsOf: (snapshot.entries ?? []).filter { !known.contains($0.id) })
        clock = snapshot.clock
        place = snapshot.place
        condition = snapshot.condition
        inventory = snapshot.inventory ?? []
    }
}
