import AVFoundation
import Foundation
import OSLog
import Speech

/// Listens to the microphone and writes down what it hears.
///
/// While the person speaks, the sound goes to our server in small pieces and the words come
/// back as they are heard, in whatever language they speak (``LiveListening``). Alongside, iOS 26
/// writes a Russian draft on the phone itself; it takes over when the server can't be had.
/// The sound is also kept in a file, so that once they stop, the whole recording can go to our
/// server for a careful second pass. The words land in the same field a person types into,
/// so they can be fixed before they are sent.
///
/// The microphone comes first (2026-11-13). It opens the moment listening starts, and from then
/// on every piece of sound goes to the file and to the server. The phone's own draft is brought
/// in after it, which right after the app opens can take seconds; what was said meanwhile waits
/// in a ``SoundFeed`` and the draft hears it first. Before, the microphone waited for the draft,
/// and what was said in those seconds was lost.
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
    /// How loud the last few seconds were, one level per piece of sound the microphone hands
    /// over (about a tenth of a second), oldest first. The input draws it as a wave.
    private(set) var levels: [Level] = []
    private var nextLevel = 0
    /// When the first bar arrived: the wave's clock starts here.
    private(set) var startedAt: Date?
    /// How much sound one bar stands for, taken from the first piece the microphone hands over.
    private(set) var barDuration: TimeInterval = 0.1

    /// One bar of the wave. The number keeps growing, so the wave can slide smoothly:
    /// each bar stays the same view as it moves left.
    struct Level: Identifiable, Equatable {
        let id: Int
        /// 0 for silence, 1 for loud.
        let value: Float
    }

    private var engine: AVAudioEngine?
    private var analyzer: SpeechAnalyzer?
    private var stream: AsyncStream<AnalyzerInput>.Continuation?
    private var reading: Task<Void, Never>?
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var task: SFSpeechRecognitionTask?
    private var settled = ""
    /// The sound of the current recording, for the clean second pass.
    private var recording: SoundRecording?
    /// The sound of the recording that just stopped, until it is taken or thrown away. It is
    /// kept apart from the current one, so that a recording started straight after a stop
    /// can't take its place.
    private var stopped: SoundRecording?
    /// The words from the server, in any language, while the person speaks.
    private var live: LiveListening?
    private var liveText = ""
    private var liveFailed = false
    /// The phone's own Russian draft: shown only when the server can't be had.
    private var deviceText = ""
    /// The sound for the phone's own draft, kept from the first moment until the draft is in.
    private var feed: SoundFeed?
    /// The phone's own draft being brought in while the microphone already listens.
    private var connecting: Task<Void, Never>?
    /// A draft made ready before anyone spoke, for the next recording.
    private var ready: Draft?
    private var preparing: Task<Void, Never>?
    /// Which recording this is. Words, sound and errors still arriving from an earlier one are
    /// not wanted in the next.
    private var take = 0
    /// Starting, stopping and throwing away take turns, each after the one before has finished.
    private var lastTurn: Task<Void, Never>?

    /// The language of the phone's own draft. The phone can listen for one language only and
    /// can't tell which one is spoken, so this is the fallback; the server hears any language.
    nonisolated static let language = Locale(identifier: "ru-RU")
    private let log = Logger(subsystem: "com.timurarefev.fairytales", category: "voice")

    /// The phone's own transcription, ready to listen: its language reserved, its model on the
    /// phone and loaded.
    nonisolated struct Draft: Sendable {
        let transcriber: SpeechTranscriber
        let analyzer: SpeechAnalyzer
        /// What the model takes; nil when it takes the microphone's sound as it is.
        let format: AVAudioFormat?
    }

    /// Starts listening. Returns false when it can't, and says why in `failure`.
    @discardableResult
    func start() async -> Bool {
        await inTurn { await self.open() }
    }

    /// Stops listening and gives back everything that was heard.
    @discardableResult
    func stop() async -> String {
        await inTurn { await self.close() }
    }

    /// Stops and throws away what was heard.
    func cancel() async {
        await inTurn { await self.throwAway() }
    }

    /// The sound of the recording that just stopped, as AAC in an MPEG-4 file, for the
    /// careful second pass. The file leaves the phone's storage as it is handed over.
    func takeRecording() -> Data? {
        defer { stopped = nil }
        return stopped?.finish()
    }

    /// Throws the sound away when nobody needs the second pass.
    func discardRecording() {
        stopped?.discard()
        stopped = nil
    }

    /// Gets the phone's own draft ready while nobody speaks yet: the language reserved, its
    /// model fetched if iOS has let it go, and loaded (`prepareToAnalyze`). Called as the app
    /// opens and whenever it comes back to the front, so the first recording finds it waiting.
    func prepare() {
        guard preparing == nil, ready == nil, !isRecording else { return }
        preparing = Task { [weak self] in
            await self?.makeReady()
        }
    }

    private func makeReady() async {
        defer { preparing = nil }
        guard await Self.canTranscribeOnDevice() else { return }
        do {
            ready = try await Self.makeDraft()
        } catch {
            log.error("could not prepare the draft: \(error, privacy: .public)")
        }
    }

    /// Runs a start, a stop or a throw-away once the one before has finished. A stop that comes
    /// while the microphone is still being switched on stops it once it is on, instead of
    /// finding nothing to stop and leaving it on; a start that comes while a stop is still
    /// tidying up doesn't have its microphone switched off by it.
    private func inTurn<Result: Sendable>(_ work: @escaping @MainActor () async -> Result) async -> Result {
        let before = lastTurn
        let turn = Task {
            await before?.value
            return await work()
        }
        lastTurn = Task { _ = await turn.value }
        return await turn.value
    }

    // MARK: - The microphone first

    private func open() async -> Bool {
        guard !isRecording else { return true }
        take += 1
        failure = nil
        text = ""
        settled = ""
        deviceText = ""
        liveText = ""
        liveFailed = false
        levels = []
        nextLevel = 0
        startedAt = nil
        // Left by a recording that broke off with a failure.
        recording?.discard()
        recording = nil

        guard await Self.allowsMicrophone() else {
            failure = "Чтобы слышать тебя, игре нужен микрофон."
            return false
        }
        let feed = SoundFeed()
        let format: AVAudioFormat
        do {
            // Off the main thread (2026-11-17): opened on it, the microphone stopped the whole
            // screen for about a fifth of a second at the press, the button and the wave with it.
            let microphone = try await Self.openMicrophone()
            engine = microphone.engine
            format = microphone.format
            recording = microphone.recording
            let live = startLive(input: format)
            self.feed = feed
            let take = take
            try await Self.startListening(microphone, live: live, feed: feed) { [weak self] heard in
                Task { @MainActor in self?.hear(heard.loudness, lasting: heard.lasting, take: take) }
            }
        } catch {
            log.error("could not start listening: \(error, privacy: .public)")
            stopEverything()
            recording?.discard()
            recording = nil
            failure = Self.line("Не получилось начать слушать.", error)
            return false
        }
        isRecording = true
        connecting = Task { [weak self] in
            await self?.connectDraft(feed, input: format)
        }
        return true
    }

    /// The microphone goes first, so nothing after the stop is recorded; then the draft says
    /// its last words.
    private func close() async -> String {
        guard isRecording else { return text }
        isRecording = false
        closeMicrophone()
        if let connecting {
            // A draft still on its way is needed only when the server's words can't be had;
            // then it is waited for, and hears everything kept for it.
            if live != nil, !liveFailed {
                connecting.cancel()
            } else {
                await connecting.value
            }
        }
        stream?.finish()
        request?.endAudio()
        try? await analyzer?.finalizeAndFinishThroughEndOfInput()
        await reading?.value
        let heard = text.trimmingCharacters(in: .whitespacesAndNewlines)
        live?.stop()
        live = nil
        stopEverything()
        stopped?.discard()
        stopped = recording
        recording = nil
        return heard
    }

    private func throwAway() async {
        guard isRecording else { return }
        isRecording = false
        closeMicrophone()
        connecting?.cancel()
        stream?.finish()
        await analyzer?.cancelAndFinishNow()
        reading?.cancel()
        stopEverything()
        recording?.discard()
        recording = nil
        text = ""
        settled = ""
    }

    // MARK: - The phone's own draft, brought in after the microphone

    /// iOS 26's transcription where it can run, dictation where it can't. Without either,
    /// listening goes on: the server's words and its second pass don't need the draft.
    private func connectDraft(_ feed: SoundFeed, input: AVAudioFormat) async {
        if await Self.canTranscribeOnDevice() {
            do {
                try await listen(feed, input: input)
                return
            } catch {
                guard !Task.isCancelled else { return }
                // The new transcription can be unavailable for reasons we can't see from here.
                // Dictation still works, and still without the network.
                log.error("new transcription failed, falling back: \(error, privacy: .public)")
            }
        }
        guard !Task.isCancelled else { return }
        do {
            try await listenWithDictation(feed)
        } catch {
            guard !Task.isCancelled else { return }
            log.error("no draft on the phone: \(error, privacy: .public)")
            feed.close()
        }
    }

    // MARK: - The new way, on the device

    private func listen(_ feed: SoundFeed, input: AVAudioFormat) async throws {
        // A draft still being prepared as the app opened is waited for rather than made twice.
        await preparing?.value
        if let prepared = ready {
            ready = nil
            do {
                try await begin(prepared, feed: feed, input: input)
                return
            } catch {
                try Task.checkCancellation()
                // Made a while ago, it may have gone stale: a fresh one gets a go.
                log.error("the prepared draft failed, making a fresh one: \(error, privacy: .public)")
            }
        }
        let draft = try await Self.makeDraft()
        try Task.checkCancellation()
        try await begin(draft, feed: feed, input: input)
    }

    /// Starts the draft and hands it the sound: first what waited, then the rest as it comes.
    private func begin(_ draft: Draft, feed: SoundFeed, input: AVAudioFormat) async throws {
        let (sequence, continuation) = AsyncStream<AnalyzerInput>.makeStream()
        try await draft.analyzer.start(inputSequence: sequence)
        guard !Task.isCancelled else {
            await draft.analyzer.cancelAndFinishNow()
            throw CancellationError()
        }
        analyzer = draft.analyzer
        stream = continuation
        let take = take
        reading = Task { [weak self] in
            await self?.readResults(from: draft.transcriber, take: take)
        }
        Self.handOver(feed, from: input, to: draft.format, into: continuation)
    }

    /// The phone's own transcription made ready to listen.
    nonisolated private static func makeDraft() async throws -> Draft {
        // The language pack belongs to the app: it has to be reserved before iOS will even say
        // whether it is downloaded, and fetched once on the first run, or again if iOS let it go.
        let locale = await SpeechTranscriber.supportedLocale(equivalentTo: language) ?? language
        let transcriber = SpeechTranscriber(locale: locale, preset: .progressiveTranscription)
        _ = try await AssetInventory.reserve(locale: locale)
        if let request = try await AssetInventory.assetInstallationRequest(supporting: [transcriber]) {
            try await request.downloadAndInstall()
        }
        let format = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [transcriber])
        let analyzer = SpeechAnalyzer(modules: [transcriber])
        // The model is loaded now rather than when the first sound comes.
        try await analyzer.prepareToAnalyze(in: format)
        return Draft(transcriber: transcriber, analyzer: analyzer, format: format)
    }

    // MARK: - The words from the server

    /// Opens the live words from our server, when the app has a token for it.
    private func startLive(input: AVAudioFormat) -> LiveListening? {
        let take = take
        guard let server = AppConfiguration.serverURL else { return nil }
        let live = LiveListening(baseURL: server, token: AppConfiguration.token, input: input) { [weak self] event in
            Task { @MainActor in self?.hearLive(event, take: take) }
        }
        self.live = live
        return live
    }

    private func hearLive(_ event: LiveListening.Event, take: Int) {
        // Words still on their way after a stop or a cancel are not wanted.
        guard live != nil, take == self.take else { return }
        switch event {
        case .words(let words):
            liveText += words
        case .failed:
            log.error("live words stopped coming; the phone's draft takes over")
            liveFailed = true
        }
        show()
    }

    /// The server's words while they come; the phone's Russian draft when they can't.
    private func show() {
        let shown = live != nil && !liveFailed ? liveText.trimmingCharacters(in: .whitespaces) : deviceText
        // The phone's draft comes several times a second while the server's words are shown:
        // setting the same words again redrew the whole day screen for nothing.
        if shown != text {
            text = shown
        }
    }

    /// Adds a bar to the wave and keeps the newest hundred.
    private func hear(_ loudness: Float, lasting: TimeInterval, take: Int) {
        // The last buffers can arrive after a stop; a finished recording draws nothing.
        guard isRecording, take == self.take else { return }
        if startedAt == nil {
            startedAt = Date()
            barDuration = lasting
        }
        // A little of the last bar carries over, so the wave flows instead of flickering.
        let value = 0.65 * loudness + 0.35 * (levels.last?.value ?? 0)
        levels.append(Level(id: nextLevel, value: value))
        nextLevel += 1
        if levels.count > 100 {
            levels.removeFirst(levels.count - 100)
        }
    }

    private func readResults(from transcriber: SpeechTranscriber, take: Int) async {
        do {
            for try await result in transcriber.results {
                // A recording that has been followed by another wants nothing more from it.
                guard take == self.take else { return }
                let heard = String(result.text.characters)
                if result.isFinal {
                    settled += settled.isEmpty ? heard : " " + heard
                    deviceText = settled
                } else {
                    // Words still being guessed are shown too, so the person sees it working.
                    deviceText = settled.isEmpty ? heard : settled + " " + heard
                }
                show()
            }
        } catch {
            guard take == self.take else { return }
            failed(error)
        }
    }

    // MARK: - The older way, still on the device

    /// Used where the new transcription isn't available: older phones, and the simulator.
    private func listenWithDictation(_ feed: SoundFeed) async throws {
        guard await Self.allowsSpeechRecognition() else {
            throw VoiceFailure.notAllowed
        }
        try Task.checkCancellation()
        let recognizer = SFSpeechRecognizer(locale: Self.language)
        guard let recognizer, recognizer.isAvailable, recognizer.supportsOnDeviceRecognition else {
            throw VoiceFailure.notHere
        }
        let request = SFSpeechAudioBufferRecognitionRequest()
        // Nothing leaves the phone: no audio to Apple, and no text either.
        request.requiresOnDeviceRecognition = true
        request.shouldReportPartialResults = true
        self.request = request
        let take = take
        task = recognizer.recognitionTask(with: request) { [weak self] result, error in
            // iOS calls this from its own thread; hop home before touching anything.
            Task { @MainActor [weak self] in
                guard let self, take == self.take else { return }
                if let result {
                    self.deviceText = result.bestTranscription.formattedString
                    self.settled = self.deviceText
                    self.show()
                }
                if let error, self.isRecording {
                    self.failed(error)
                }
            }
        }
        Self.handOver(feed, to: request)
    }

    enum VoiceFailure: LocalizedError {
        case notAllowed
        case notHere
        case noMicrophone

        var errorDescription: String? {
            switch self {
            case .notAllowed: "Распознавание речи не разрешено в настройках."
            case .notHere: "Этот телефон не умеет расшифровывать сам."
            case .noMicrophone: "Микрофон не даёт звука."
            }
        }
    }

    // MARK: - Failing and cleaning up

    private func failed(_ error: any Error) {
        log.error("listening stopped: \(error, privacy: .public)")
        guard isRecording else { return }
        isRecording = false
        failure = Self.line("Не расслышал. Попробуй ещё раз.", error)
        stopEverything()
        recording?.discard()
        recording = nil
    }

    /// The person sees a plain line; while we are still building, the reason comes with it.
    private static func line(_ text: String, _ error: any Error) -> String {
        #if DEBUG
        return "\(text) (\(error.localizedDescription))"
        #else
        return text
        #endif
    }

    private func closeMicrophone() {
        engine?.inputNode.removeTap(onBus: 0)
        engine?.stop()
        engine = nil
    }

    private func stopEverything() {
        closeMicrophone()
        connecting?.cancel()
        connecting = nil
        feed?.close()
        feed = nil
        live?.cancel()
        live = nil
        request?.endAudio()
        task?.cancel()
        request = nil
        task = nil
        analyzer = nil
        stream = nil
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    // MARK: - Work iOS does on its own threads

    /// The microphone made ready: iOS's engine for it, the format it speaks, and the file its
    /// sound goes to. Handed between threads whole; only one of them has it at a time.
    nonisolated struct Microphone: @unchecked Sendable {
        let engine: AVAudioEngine
        let format: AVAudioFormat
        /// Without a file there is no second pass, but the words still come.
        let recording: SoundRecording?
    }

    /// Opens iOS's sound session and the microphone, away from the main thread: this is what
    /// takes the fifth of a second.
    @concurrent
    nonisolated private static func openMicrophone() async throws -> Microphone {
        // The session has to be live before the microphone will say what format it speaks;
        // asking first gives an empty format and the audio layer refuses with -50.
        try openSession()
        let engine = AVAudioEngine()
        let format = try inputFormat(of: engine)
        return Microphone(engine: engine, format: format, recording: try? SoundRecording(format: format))
    }

    /// Opens the tap: every piece of sound goes to the wave, the file, the server and the feed
    /// for the phone's own draft. Away from the main thread too: starting the engine takes time.
    @concurrent
    nonisolated private static func startListening(
        _ microphone: Microphone,
        live: LiveListening?,
        feed: SoundFeed,
        loudness: @escaping @Sendable ((loudness: Float, lasting: TimeInterval)) -> Void
    ) async throws {
        let recording = microphone.recording
        microphone.engine.inputNode.installTap(onBus: 0, bufferSize: 4096, format: microphone.format) { buffer, _ in
            loudness((Self.loudness(of: buffer), Double(buffer.frameLength) / buffer.format.sampleRate))
            recording?.write(buffer)
            live?.append(buffer)
            feed.give(buffer)
        }
        microphone.engine.prepare()
        try microphone.engine.start()
    }

    /// Hands the feed's sound to the analyzer, converting it to the format it wants.
    nonisolated private static func handOver(
        _ feed: SoundFeed,
        from inputFormat: AVAudioFormat,
        to analyzerFormat: AVAudioFormat?,
        into continuation: AsyncStream<AnalyzerInput>.Continuation
    ) {
        let converter = analyzerFormat.flatMap { AVAudioConverter(from: inputFormat, to: $0) }
        feed.attach { buffer in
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
    }

    /// The same for dictation, which takes the microphone's sound as it is.
    nonisolated private static func handOver(_ feed: SoundFeed, to request: SFSpeechAudioBufferRecognitionRequest) {
        feed.attach { buffer in
            request.append(buffer)
        }
    }

    /// How loud the buffer is: 0 at -45 dB, a quiet room, and 0.8 at -30 dB, ordinary speech
    /// measured on the owner's phone. Louder goes past 1, up to 2, and the wave draws it
    /// standing out past its edges.
    nonisolated private static func loudness(of buffer: AVAudioPCMBuffer) -> Float {
        guard let samples = buffer.floatChannelData?[0], buffer.frameLength > 0 else { return 0 }
        let frames = Int(buffer.frameLength)
        var power: Float = 0
        for index in 0 ..< frames {
            power += samples[index] * samples[index]
        }
        let decibels = 10 * log10(max(power / Float(frames), 1e-10))
        return min(max(0.8 * (decibels + 45) / 15, 0), 2)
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
