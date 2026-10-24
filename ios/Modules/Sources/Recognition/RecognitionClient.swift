import Diary
import Foundation

/// Why recognition didn't happen. The person sees a short line; the details go to the log.
public enum RecognitionError: Error, Equatable, Sendable {
    /// The app was built without a server address or token.
    case notConfigured
    /// The phone has no way to reach the server right now; the input waits.
    case offline
    /// Our token is wrong or missing.
    case notAllowed
    /// Too many requests in a short time.
    case tooOften
    /// The server or the model said no.
    case server(status: Int)
    /// The answer didn't fit the contract.
    case unreadableAnswer
}

/// Asks our server to make sense of what a person wrote.
public struct RecognitionClient: Sendable {
    public struct Configuration: Sendable {
        public var baseURL: URL
        /// Shared token that keeps strangers from spending our model budget.
        public var token: String

        public init(baseURL: URL, token: String) {
            self.baseURL = baseURL
            self.token = token
        }
    }

    private let configuration: Configuration
    private let session: URLSession

    public init(configuration: Configuration, session: URLSession = .shared) {
        self.configuration = configuration
        self.session = session
    }

    /// - Parameter photos: small JPEGs, already prepared by ``PhotoPreparation``.
    public func recognize(text: String, photos: [Data] = [], on day: DiaryDay) async throws -> RecognizedAnswer {
        guard !configuration.token.isEmpty else { throw RecognitionError.notConfigured }

        var request = URLRequest(url: configuration.baseURL.appending(path: "v1/recognize"))
        request.httpMethod = "POST"
        request.setValue("Bearer \(configuration.token)", forHTTPHeaderField: "Authorization")
        if photos.isEmpty {
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try JSONEncoder().encode(Request(text: text, localDate: day.description))
        } else {
            // Photos go as a form: base64 inside JSON would make each one a third bigger.
            let boundary = "fairytales.\(UUID().uuidString)"
            request.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")
            request.httpBody = Self.form(text: text, localDate: day.description, photos: photos, boundary: boundary)
        }
        request.timeoutInterval = 120

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
        } catch let error as URLError where error.code == .notConnectedToInternet || error.code == .networkConnectionLost {
            throw RecognitionError.offline
        } catch {
            throw RecognitionError.server(status: 0)
        }

        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        switch status {
        case 200:
            break
        case 401, 403:
            throw RecognitionError.notAllowed
        case 429:
            throw RecognitionError.tooOften
        default:
            throw RecognitionError.server(status: status)
        }

        guard let envelope = try? JSONDecoder().decode(Envelope.self, from: data) else {
            throw RecognitionError.unreadableAnswer
        }
        return envelope.answer
    }

    /// Builds the form by hand: one text field, one date field and a part per photo.
    private static func form(text: String, localDate: String, photos: [Data], boundary: String) -> Data {
        var body = Data()
        func line(_ text: String) {
            body.append(Data(text.utf8))
        }
        for (name, value) in [("text", text), ("localDate", localDate)] {
            line("--\(boundary)\r\n")
            line("Content-Disposition: form-data; name=\"\(name)\"\r\n\r\n")
            line(value)
            line("\r\n")
        }
        for (index, photo) in photos.enumerated() {
            line("--\(boundary)\r\n")
            line("Content-Disposition: form-data; name=\"image\"; filename=\"photo\(index + 1).jpg\"\r\n")
            line("Content-Type: image/jpeg\r\n\r\n")
            body.append(photo)
            line("\r\n")
        }
        line("--\(boundary)--\r\n")
        return body
    }

    private struct Request: Encodable {
        var text: String
        var localDate: String
    }

    private struct Envelope: Decodable {
        var answer: RecognizedAnswer
    }
}
