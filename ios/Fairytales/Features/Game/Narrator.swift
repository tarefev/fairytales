import AVFoundation
import Foundation
import Observation

/// Reads the story aloud: the master's lines, what happened while away, the bad dream.
///
/// The voice comes from our server (a storyteller voice model); while one line plays, the next
/// is already being fetched. When the server can't be had, the phone's own Russian voice reads.
@Observable
final class Narrator {
    /// The switch in the corner. Remembered between launches; on by default.
    var isOn: Bool {
        didSet {
            UserDefaults.standard.set(isOn, forKey: "narrator.on")
            if !isOn { stop() }
        }
    }
    /// The line being read now, to mark it on screen.
    private(set) var reading: Int?

    private let client: GameClient
    private var queue: [GameEntry] = []
    private var voices: [Int: Task<Data?, Never>] = [:]
    private var player: AVAudioPlayer?
    private let synthesizer = AVSpeechSynthesizer()
    private var playing: Task<Void, Never>?

    init(client: GameClient) {
        self.client = client
        isOn = UserDefaults.standard.object(forKey: "narrator.on") as? Bool ?? true
    }

    static func isStory(_ entry: GameEntry) -> Bool {
        ["narration", "away", "dream"].contains(entry.kind)
    }

    /// New lines have come. At the first opening only the last line is read, not the whole story.
    func arrived(_ entries: [GameEntry], firstOpening: Bool) {
        guard isOn else { return }
        let story = entries.filter(Self.isStory)
        let toRead = firstOpening ? Array(story.suffix(1)) : story
        for entry in toRead {
            fetch(entry)
            queue.append(entry)
        }
        playNext()
    }

    /// Reads one line on request, cutting off whatever was playing.
    func read(_ entry: GameEntry) {
        stop()
        fetch(entry)
        queue = [entry]
        playNext()
    }

    func stop() {
        queue.removeAll()
        playing?.cancel()
        playing = nil
        player?.stop()
        player = nil
        if synthesizer.isSpeaking { synthesizer.stopSpeaking(at: .immediate) }
        reading = nil
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    private func fetch(_ entry: GameEntry) {
        guard voices[entry.id] == nil else { return }
        let client = client
        let text = entry.text
        voices[entry.id] = Task { try? await client.speak(text) }
    }

    private func playNext() {
        guard playing == nil, !queue.isEmpty else { return }
        let entry = queue.removeFirst()
        playing = Task { [weak self] in
            await self?.play(entry)
            guard let self, !Task.isCancelled else { return }
            playing = nil
            reading = nil
            if queue.isEmpty {
                try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
            } else {
                playNext()
            }
        }
    }

    private func play(_ entry: GameEntry) async {
        reading = entry.id
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playback, mode: .spokenAudio, options: [.duckOthers])
        try? session.setActive(true)
        if let audio = await voices[entry.id]?.value, let player = try? AVAudioPlayer(data: audio) {
            self.player = player
            player.play()
            while player.isPlaying, !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(200))
            }
            return
        }
        // No voice from the server: the phone reads in its own voice.
        voices[entry.id] = nil
        let utterance = AVSpeechUtterance(string: entry.text)
        utterance.voice = Self.bestRussianVoice
        synthesizer.speak(utterance)
        try? await Task.sleep(for: .milliseconds(300))
        while synthesizer.isSpeaking, !Task.isCancelled {
            try? await Task.sleep(for: .milliseconds(200))
        }
    }

    private static let bestRussianVoice: AVSpeechSynthesisVoice? = {
        let russian = AVSpeechSynthesisVoice.speechVoices().filter { $0.language.hasPrefix("ru") }
        return russian.max { $0.quality.rawValue < $1.quality.rawValue } ?? AVSpeechSynthesisVoice(language: "ru-RU")
    }()
}
