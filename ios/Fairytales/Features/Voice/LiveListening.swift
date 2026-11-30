import AVFoundation
import Foundation

/// Speech written down on our server while it is spoken, in whatever language the person
/// speaks. The microphone's sound goes out in small pieces over a WebSocket, and words come
/// back as they are heard.
///
/// The phone's own Russian draft keeps running alongside and takes over when this can't be
/// had: no connection, no token, or the server stops answering.
///
/// The microphone's thread converts and sends; URLSession calls back on its own queue. Nothing
/// here is changed after it is made, which is what makes sharing it between them safe.
nonisolated final class LiveListening: @unchecked Sendable {
    enum Event: Sendable {
        /// A few new words, to add to what was heard so far.
        case words(String)
        /// The server can't be had; the phone's draft should take over.
        case failed
    }

    /// What the server takes: 16-bit mono at 24 kHz.
    private static let wire = AVAudioFormat(commonFormat: .pcmFormatInt16, sampleRate: 24_000, channels: 1, interleaved: true)!

    private let task: URLSessionWebSocketTask
    private let converter: AVAudioConverter?
    private let inputRate: Double
    private let heard: @Sendable (Event) -> Void

    /// Connects straight away. Nil when the app has no token to connect with.
    init?(baseURL: URL, token: String, input: AVAudioFormat, heard: @escaping @Sendable (Event) -> Void) {
        guard !token.isEmpty,
              var parts = URLComponents(url: baseURL.appending(path: "v1/listen"), resolvingAgainstBaseURL: false) else {
            return nil
        }
        parts.scheme = parts.scheme == "http" ? "ws" : "wss"
        guard let url = parts.url else { return nil }
        var request = URLRequest(url: url)
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        task = URLSession.shared.webSocketTask(with: request)
        converter = AVAudioConverter(from: input, to: Self.wire)
        inputRate = input.sampleRate
        self.heard = heard
        task.resume()
        receive()
    }

    /// Sends a piece of the microphone's sound, converted to what the server takes.
    func append(_ buffer: AVAudioPCMBuffer) {
        guard let converter else { return }
        let capacity = AVAudioFrameCount(Double(buffer.frameLength) * Self.wire.sampleRate / inputRate) + 64
        guard let converted = AVAudioPCMBuffer(pcmFormat: Self.wire, frameCapacity: capacity) else { return }
        var given = false
        var error: NSError?
        converter.convert(to: converted, error: &error) { _, status in
            if given {
                status.pointee = .noDataNow
                return nil
            }
            given = true
            status.pointee = .haveData
            return buffer
        }
        guard error == nil, converted.frameLength > 0, let samples = converted.int16ChannelData else { return }
        task.send(.data(Data(bytes: samples[0], count: Int(converted.frameLength) * 2))) { _ in }
    }

    /// The person stopped: says so and closes. The clean text comes from the second pass,
    /// so there is nothing left to wait for here.
    func stop() {
        task.send(.string(#"{"type":"stop"}"#)) { [task] _ in
            task.cancel(with: .normalClosure, reason: nil)
        }
    }

    /// Thrown away: closes at once.
    func cancel() {
        task.cancel(with: .goingAway, reason: nil)
    }

    private func receive() {
        task.receive { [weak self] result in
            guard let self else { return }
            switch result {
            case .success(.string(let text)):
                handle(text)
                receive()
            case .success:
                receive()
            case .failure:
                heard(.failed)
            }
        }
    }

    private func handle(_ text: String) {
        struct Message: Decodable {
            let type: String
            let text: String?
        }
        guard let message = try? JSONDecoder().decode(Message.self, from: Data(text.utf8)) else { return }
        switch message.type {
        case "words":
            heard(.words(message.text ?? ""))
        case "error":
            heard(.failed)
        default:
            break
        }
    }
}
