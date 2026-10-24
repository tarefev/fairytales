import Foundation
import Testing
import Diary
import Recognition

// The stub answers through one shared hook, so these tests run one at a time.
@Suite(.serialized)
struct RecognitionClientTests {
    let day = DiaryDay(year: 2026, month: 9, day: 20)

    @Test func anAnswerComesBackWhenAllIsWell() async throws {
        let client = stubbed { request in
            #expect(request.url?.path() == "/v1/recognize")
            #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer secret")
            return (200, Data(pancakesAndWine.utf8))
        }
        let answer = try await client.recognize(text: "three pancakes and a glass of wine", on: day)
        #expect(answer.items.count == 2)
    }

    @Test func theRequestCarriesTheTextAndTheDay() async throws {
        let client = stubbed { request in
            let body = try? JSONSerialization.jsonObject(with: request.httpBodyData ?? Data()) as? [String: String]
            #expect(body?["text"] == "250 g of rice")
            #expect(body?["localDate"] == "2026-09-20")
            return (200, Data(pancakesAndWine.utf8))
        }
        _ = try await client.recognize(text: "250 g of rice", on: day)
    }

    @Test(arguments: [(401, RecognitionError.notAllowed), (429, .tooOften), (500, .server(status: 500))])
    func failuresAreTold(status: Int, expected: RecognitionError) async throws {
        let client = stubbed { _ in (status, Data("{}".utf8)) }
        await #expect(throws: expected) {
            try await client.recognize(text: "rice", on: day)
        }
    }

    @Test func anAnswerWeCannotReadIsAFailure() async throws {
        let client = stubbed { _ in (200, Data("not json at all".utf8)) }
        await #expect(throws: RecognitionError.unreadableAnswer) {
            try await client.recognize(text: "rice", on: day)
        }
    }

    @Test func withoutATokenWeDontEvenAsk() async throws {
        let client = RecognitionClient(
            configuration: .init(baseURL: URL(string: "https://api.example.com")!, token: ""),
            session: .shared
        )
        await #expect(throws: RecognitionError.notConfigured) {
            try await client.recognize(text: "rice", on: day)
        }
    }

    private func stubbed(_ handler: @escaping @Sendable (URLRequest) -> (Int, Data)) -> RecognitionClient {
        StubProtocol.handler = handler
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [StubProtocol.self]
        return RecognitionClient(
            configuration: .init(baseURL: URL(string: "https://api.example.com")!, token: "secret"),
            session: URLSession(configuration: configuration)
        )
    }
}

/// Answers requests in the test instead of the network.
final class StubProtocol: URLProtocol {
    nonisolated(unsafe) static var handler: (@Sendable (URLRequest) -> (Int, Data))?

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}

    override func startLoading() {
        guard let handler = Self.handler else {
            client?.urlProtocol(self, didFailWithError: URLError(.unsupportedURL))
            return
        }
        let (status, data) = handler(request)
        let response = HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: data)
        client?.urlProtocolDidFinishLoading(self)
    }
}

extension URLRequest {
    /// URLProtocol hands the body over as a stream, so read it back when it isn't inline.
    var httpBodyData: Data? {
        if let httpBody { return httpBody }
        guard let stream = httpBodyStream else { return nil }
        stream.open()
        defer { stream.close() }
        var data = Data()
        let size = 4096
        let buffer = UnsafeMutablePointer<UInt8>.allocate(capacity: size)
        defer { buffer.deallocate() }
        while stream.hasBytesAvailable {
            let read = stream.read(buffer, maxLength: size)
            if read <= 0 { break }
            data.append(buffer, count: read)
        }
        return data
    }
}
