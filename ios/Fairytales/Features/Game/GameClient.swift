import Foundation

/// One line of the story as the server tells it.
struct GameEntry: Codable, Identifiable, Equatable {
    let id: Int
    let kind: String // narration, player, away, dream
    let text: String
    let clock: String
}

/// What the server answers to every request: what is new and where the hero is.
struct GameSnapshot: Codable {
    let entries: [GameEntry]?
    let clock: String
    let place: String
    let condition: String
    let inventory: [String]?
}

/// Talks to the game on the Fairytales server.
struct GameClient {
    let baseURL: URL
    let token: String

    private static let session: URLSession = {
        let configuration = URLSessionConfiguration.default
        configuration.timeoutIntervalForRequest = 300 // a move after a long absence is two calls to the model
        return URLSession(configuration: configuration)
    }()

    func open(after last: Int) async throws -> GameSnapshot {
        var components = URLComponents(url: baseURL.appending(path: "v1/game"), resolvingAgainstBaseURL: false)!
        components.queryItems = [URLQueryItem(name: "after", value: String(last))]
        return try await send(URLRequest(url: components.url!))
    }

    func act(_ text: String) async throws -> GameSnapshot {
        var request = URLRequest(url: baseURL.appending(path: "v1/game/act"))
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONEncoder().encode(["text": text])
        return try await send(request)
    }

    private func send(_ request: URLRequest) async throws -> GameSnapshot {
        var request = request
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        let (data, response) = try await Self.session.data(for: request)
        guard let http = response as? HTTPURLResponse, http.statusCode == 200 else {
            let message = (try? JSONDecoder().decode([String: String].self, from: data))?["error"]
            throw GameError.server(message ?? "Сервер не ответил как надо")
        }
        return try JSONDecoder().decode(GameSnapshot.self, from: data)
    }
}

enum GameError: LocalizedError {
    case server(String)
    var errorDescription: String? {
        switch self {
        case .server(let message): message
        }
    }
}
