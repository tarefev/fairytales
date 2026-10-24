import Diary
import Foundation
import Recognition
import SwiftUI

@main
struct FairytalesApp: App {
    private let start: Result<DayModel, any Error>

    init() {
        start = Result {
            let folder = try Self.dataFolder()
            return try DayModel(
                database: DiaryDatabase(at: folder.appending(path: "fairytales.sqlite")),
                photos: PhotoStore(directory: folder.appending(path: "photos")),
                client: Self.recognitionClient()
            )
        }
    }

    var body: some Scene {
        WindowGroup {
            switch start {
            case .success(let model):
                DayView(model: model)
            case .failure(let error):
                ContentUnavailableView(
                    "Fairytales can't open its diary",
                    systemImage: "exclamationmark.triangle",
                    description: Text(error.localizedDescription)
                )
            }
        }
    }

    /// The diary and its photos live in Application Support, which iOS backs up and never clears.
    private static func dataFolder() throws -> URL {
        try FileManager.default.url(
            for: .applicationSupportDirectory,
            in: .userDomainMask,
            appropriateFor: nil,
            create: true
        )
    }

    /// There is no server for this app yet; until there is one, it runs without it.
    private static func recognitionClient() -> RecognitionClient? {
        let token = AppConfiguration.token
        guard let url = AppConfiguration.serverURL, !token.isEmpty else { return nil }
        return RecognitionClient(configuration: .init(baseURL: url, token: token))
    }
}
