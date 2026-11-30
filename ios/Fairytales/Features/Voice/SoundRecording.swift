import AVFoundation
import Foundation

/// The sound of one recording, written to a file as it comes in, for the careful second pass
/// on our server. AAC in an MPEG-4 file: small enough to send quickly, and a format the speech
/// model reads.
///
/// The microphone's own thread writes; the main thread finishes or discards once listening has
/// stopped. A lock keeps the two apart, which is what makes sharing it between them safe.
nonisolated final class SoundRecording: @unchecked Sendable {
    private let url: URL
    private var file: AVAudioFile?
    private let lock = NSLock()

    /// - Parameter format: what the microphone hands over; the file takes buffers in it.
    init(format: AVAudioFormat) throws {
        url = FileManager.default.temporaryDirectory.appending(path: "voice-\(UUID().uuidString).m4a")
        let settings: [String: Any] = [
            AVFormatIDKey: kAudioFormatMPEG4AAC,
            AVSampleRateKey: format.sampleRate,
            AVNumberOfChannelsKey: format.channelCount,
            // Plenty for a voice: about 8 KB a second.
            AVEncoderBitRateKey: 64_000,
        ]
        file = try AVAudioFile(
            forWriting: url,
            settings: settings,
            commonFormat: format.commonFormat,
            interleaved: format.isInterleaved
        )
    }

    func write(_ buffer: AVAudioPCMBuffer) {
        lock.withLock {
            try? file?.write(from: buffer)
        }
    }

    /// Closes the file and gives back its bytes; the file itself is removed from the phone.
    func finish() -> Data? {
        lock.withLock {
            // Letting go of the file writes its ending; until then it can't be read.
            file = nil
        }
        defer { try? FileManager.default.removeItem(at: url) }
        guard let data = try? Data(contentsOf: url), !data.isEmpty else { return nil }
        return data
    }

    /// Throws the sound away.
    func discard() {
        lock.withLock {
            file = nil
        }
        try? FileManager.default.removeItem(at: url)
    }
}
