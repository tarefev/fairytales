import AVFoundation
import Foundation
import OSLog
import Speech

/// Listens to the microphone and writes down what it hears, on the phone itself.
///
/// Nothing is sent anywhere: iOS 26 transcribes on the device, so speaking is free and
/// works without a connection. The words land in the same field a person types into,
/// so they can be fixed before they are sent.
///
/// Everything iOS calls back on its own threads — permission answers, audio buffers — lives
/// in the `nonisolated` functions at the bottom. Written inside this main-actor class, those
/// callbacks would be expected on the main thread, and the app would stop dead.
@Observable
@MainActor
final class VoiceRecorder {
    /// What has been heard so far, settled words plus the ones still being guessed.
    private(set) var text = ""
    private(set) var isRecording = false
    /// A short line for the person when the microphone or the language isn't available.
    private(set) var failure: String?

    private var engine: AVAudioEngine?
    private var analyzer: SpeechAnalyzer?
    private var stream: AsyncStream<AnalyzerInput>.Continuation?
    private var reading: Task<Void, Never>?
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var task: SFSpeechRecognitionTask?
    private var settled = ""
    private let log = Logger(subsystem: "com.timurarefev.fairytales", category: "voice")

    /// Starts listening. Returns false when it can't, and says why in `failure`.
    @discardableResult
    func start() async -> Bool {
        guard !isRecording else { return true }
        failure = nil
        text = ""
        settled = ""

        guard await Self.allowsMicrophone() else {
            failure = "Fairytales needs the microphone to hear you."
            return false
        }
        do {
            if await Self.canTranscribeOnDevice() {
                do {
                    try await listen()
                } catch {
                    // The new transcription can be unavailable for reasons we can't see
                    // from here. Dictation still works, and still without the network.
                    log.error("new transcription failed, falling back: \(error, privacy: .public)")
                    stopEverything()
                    try await listenWithDictation()
                }
            } else {
                try await listenWithDictation()
            }
            isRecording = true
            return true
        } catch {
            log.error("could not start listening: \(error, privacy: .public)")
            stopEverything()
            failure = Self.line("Couldn't start listening.", error)
            return false
        }
    }

    /// Stops listening and gives back everything that was heard.
    @discardableResult
    func stop() async -> String {
        guard isRecording else { return text }
        isRecording = false
        stream?.finish()
        request?.endAudio()
        try? await analyzer?.finalizeAndFinishThroughEndOfInput()
        await reading?.value
        stopEverything()
        return text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Stops and throws away what was heard.
    func cancel() async {
        guard isRecording else { return }
        isRecording = false
        stream?.finish()
        await analyzer?.cancelAndFinishNow()
        reading?.cancel()
        stopEverything()
        text = ""
        settled = ""
    }

    // MARK: - The new way, on the device

    private func listen() async throws {
        // The language pack belongs to the app: it has to be reserved before iOS will
        // even say whether it is downloaded, and fetched once on the first run.
        let locale = await SpeechTranscriber.supportedLocale(equivalentTo: .current)
            ?? Locale(identifier: "en-US")
        let transcriber = SpeechTranscriber(locale: locale, preset: .progressiveTranscription)
        try await AssetInventory.reserve(locale: locale)
        if let request = try await AssetInventory.assetInstallationRequest(supporting: [transcriber]) {
            try await request.downloadAndInstall()
        }

        let analyzer = SpeechAnalyzer(modules: [transcriber])
        self.analyzer = analyzer

        // The session has to be live before the microphone will say what format it speaks;
        // asking first gives an empty format and the audio layer refuses with -50.
        try Self.openSession()
        let engine = AVAudioEngine()
        self.engine = engine
        let inputFormat = try Self.inputFormat(of: engine)
        let analyzerFormat = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [transcriber])

        let (stream, continuation) = AsyncStream<AnalyzerInput>.makeStream()
        self.stream = continuation

        reading = Task { [weak self] in
            await self?.readResults(from: transcriber)
        }
        try Self.startListening(engine: engine, from: inputFormat, to: analyzerFormat, into: continuation)
        try await analyzer.start(inputSequence: stream)
    }

    private func readResults(from transcriber: SpeechTranscriber) async {
        do {
            for try await result in transcriber.results {
                let heard = String(result.text.characters)
                if result.isFinal {
                    settled += settled.isEmpty ? heard : " " + heard
                    text = settled
                } else {
                    // Words still being guessed are shown too, so the person sees it working.
                    text = settled.isEmpty ? heard : settled + " " + heard
                }
            }
        } catch {
            failed(error)
        }
    }

    // MARK: - The older way, still on the device

    /// Used where the new transcription isn't available: older phones, and the simulator.
    private func listenWithDictation() async throws {
        guard await Self.allowsSpeechRecognition() else {
            throw VoiceFailure.notAllowed
        }
        let recognizer = SFSpeechRecognizer(locale: .current) ?? SFSpeechRecognizer(locale: Locale(identifier: "en-US"))
        guard let recognizer, recognizer.isAvailable, recognizer.supportsOnDeviceRecognition else {
            throw VoiceFailure.notHere
        }
        let request = SFSpeechAudioBufferRecognitionRequest()
        // Nothing leaves the phone: no audio to Apple, and no text either.
        request.requiresOnDeviceRecognition = true
        request.shouldReportPartialResults = true
        self.request = request

        try Self.openSession()
        let engine = AVAudioEngine()
        self.engine = engine
        try Self.startListening(engine: engine, into: request)

        task = recognizer.recognitionTask(with: request) { [weak self] result, error in
            // iOS calls this from its own thread; hop home before touching anything.
            Task { @MainActor [weak self] in
                guard let self else { return }
                if let result {
                    self.text = result.bestTranscription.formattedString
                    self.settled = self.text
                }
                if let error, self.isRecording {
                    self.failed(error)
                }
            }
        }
    }

    enum VoiceFailure: LocalizedError {
        case notAllowed
        case notHere
        case noMicrophone

        var errorDescription: String? {
            switch self {
            case .notAllowed: "Speech recognition isn't allowed."
            case .notHere: "This phone can't transcribe on its own."
            case .noMicrophone: "The microphone isn't giving any sound."
            }
        }
    }

    // MARK: - Failing and cleaning up

    private func failed(_ error: any Error) {
        log.error("listening stopped: \(error, privacy: .public)")
        guard isRecording else { return }
        isRecording = false
        failure = Self.line("Couldn't hear that. Try again.", error)
        stopEverything()
    }

    /// The person sees a plain line; while we are still building, the reason comes with it.
    private static func line(_ text: String, _ error: any Error) -> String {
        #if DEBUG
        return "\(text) (\(error.localizedDescription))"
        #else
        return text
        #endif
    }

    private func stopEverything() {
        request?.endAudio()
        task?.cancel()
        request = nil
        task = nil
        engine?.inputNode.removeTap(onBus: 0)
        engine?.stop()
        engine = nil
        analyzer = nil
        stream = nil
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    // MARK: - Work iOS does on its own threads

    /// Feeds the microphone into the analyzer, converting the sound to the format it wants.
    nonisolated private static func startListening(
        engine: AVAudioEngine,
        from inputFormat: AVAudioFormat,
        to analyzerFormat: AVAudioFormat?,
        into continuation: AsyncStream<AnalyzerInput>.Continuation
    ) throws {
        let converter = analyzerFormat.flatMap { AVAudioConverter(from: inputFormat, to: $0) }
        engine.inputNode.installTap(onBus: 0, bufferSize: 4096, format: inputFormat) { buffer, _ in
            guard let analyzerFormat, let converter else {
                continuation.yield(AnalyzerInput(buffer: buffer))
                return
            }
            // The microphone and the model rarely agree on a sample rate.
            let ratio = analyzerFormat.sampleRate / inputFormat.sampleRate
            let capacity = AVAudioFrameCount(Double(buffer.frameLength) * ratio) + 1024
            guard let converted = AVAudioPCMBuffer(pcmFormat: analyzerFormat, frameCapacity: capacity) else { return }
            var taken = false
            var error: NSError?
            converter.convert(to: converted, error: &error) { _, status in
                if taken {
                    status.pointee = .noDataNow
                    return nil
                }
                taken = true
                status.pointee = .haveData
                return buffer
            }
            if error == nil, converted.frameLength > 0 {
                continuation.yield(AnalyzerInput(buffer: converted))
            }
        }
        engine.prepare()
        try engine.start()
    }

    /// The same, for dictation, which takes the microphone's sound as it is.
    nonisolated private static func startListening(
        engine: AVAudioEngine,
        into request: SFSpeechAudioBufferRecognitionRequest
    ) throws {
        let format = try inputFormat(of: engine)
        engine.inputNode.installTap(onBus: 0, bufferSize: 4096, format: format) { buffer, _ in
            request.append(buffer)
        }
        engine.prepare()
        try engine.start()
    }

    /// What the microphone is actually giving us, once the session is live.
    nonisolated private static func inputFormat(of engine: AVAudioEngine) throws -> AVAudioFormat {
        let format = engine.inputNode.outputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0 else {
            throw VoiceFailure.noMicrophone
        }
        return format
    }

    nonisolated private static func openSession() throws {
        let session = AVAudioSession.sharedInstance()
        // .measurement is the mode for listening; .spokenAudio is for playing speech back,
        // and asking for it here is refused with a plain "bad parameter".
        try session.setCategory(.record, mode: .measurement, options: .duckOthers)
        try session.setActive(true, options: .notifyOthersOnDeactivation)
    }

    /// Whether iOS 26's own transcription can run here.
    nonisolated private static func canTranscribeOnDevice() async -> Bool {
        guard SpeechTranscriber.isAvailable else { return false }
        return !(await SpeechTranscriber.supportedLocales.isEmpty)
    }

    nonisolated private static func allowsMicrophone() async -> Bool {
        switch AVAudioApplication.shared.recordPermission {
        case .granted:
            return true
        case .denied:
            return false
        default:
            return await withCheckedContinuation { continuation in
                AVAudioApplication.requestRecordPermission { granted in
                    continuation.resume(returning: granted)
                }
            }
        }
    }

    nonisolated private static func allowsSpeechRecognition() async -> Bool {
        switch SFSpeechRecognizer.authorizationStatus() {
        case .authorized:
            return true
        case .denied, .restricted:
            return false
        default:
            return await withCheckedContinuation { continuation in
                SFSpeechRecognizer.requestAuthorization { status in
                    continuation.resume(returning: status == .authorized)
                }
            }
        }
    }
}
