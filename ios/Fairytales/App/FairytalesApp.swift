import SwiftUI

@main
struct FairytalesApp: App {
    private let game: GameModel? = {
        let token = AppConfiguration.token
        guard let url = AppConfiguration.serverURL, !token.isEmpty else { return nil }
        return GameModel(client: GameClient(baseURL: url, token: token))
    }()

    var body: some Scene {
        WindowGroup {
            if let game {
                GameView(model: game)
            } else {
                ContentUnavailableView(
                    "Нет адреса сервера",
                    systemImage: "network.slash",
                    description: Text("Заполни ios/Config/Local.xcconfig: FAIRYTALES_API_URL и FAIRYTALES_TOKEN.")
                )
            }
        }
    }
}
