import Foundation

/// Where the app talks to and with what token.
///
/// Both come from `ios/Config/App.xcconfig`, which picks up `Local.xcconfig` when it is
/// there. Neither is committed, and this app has no server of its own yet: until one
/// exists, both are empty and the app runs without it.
enum AppConfiguration {
    static var serverURL: URL? {
        string(for: "FairytalesAPIURL").flatMap(URL.init(string:))
    }

    static var token: String {
        string(for: "FairytalesToken") ?? ""
    }

    private static func string(for key: String) -> String? {
        guard let value = Bundle.main.object(forInfoDictionaryKey: key) as? String,
              !value.isEmpty else {
            return nil
        }
        return value
    }
}
