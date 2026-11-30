import AVFoundation
import Foundation

/// The microphone's sound on its way to the phone's own draft.
///
/// The microphone opens before the draft is ready, and right after the app opens the draft can
/// take seconds to come. Until it does, the sound waits here; the draft hears it first, then the
/// rest as it is spoken, so it still starts from the first word.
///
/// The microphone's thread gives; the main thread attaches and closes. A lock keeps them apart,
/// which is what makes sharing it between them safe.
nonisolated final class SoundFeed: @unchecked Sendable {
    private let lock = NSLock()
    private var waiting: [AVAudioPCMBuffer] = []
    private var waitingSeconds: Double = 0
    private var listener: ((AVAudioPCMBuffer) -> Void)?
    private var isClosed = false
    /// How much sound waits at most; past it the oldest goes. A draft that hasn't come in a minute
    /// is stuck, and the sound itself is safe anyway: in the file and on the server.
    private let longest: Double

    init(keeping longest: Double = 60) {
        self.longest = longest
    }

    /// A piece of the microphone's sound.
    func give(_ buffer: AVAudioPCMBuffer) {
        lock.withLock {
            guard !isClosed else { return }
            if let listener {
                listener(buffer)
                return
            }
            // What waits is a copy in memory of its own: the microphone's buffer is its business.
            guard let copy = Self.copy(of: buffer) else { return }
            waiting.append(copy)
            waitingSeconds += Self.seconds(of: copy)
            while waitingSeconds > longest, waiting.count > 1 {
                waitingSeconds -= Self.seconds(of: waiting.removeFirst())
            }
        }
    }

    /// From now on the sound goes to `listener`, starting with everything that waited.
    func attach(_ listener: @escaping (AVAudioPCMBuffer) -> Void) {
        lock.withLock {
            guard !isClosed else { return }
            for buffer in waiting {
                listener(buffer)
            }
            waiting = []
            waitingSeconds = 0
            self.listener = listener
        }
    }

    /// Nobody wants the sound any more: what waits is let go, and nothing more is taken.
    func close() {
        lock.withLock {
            isClosed = true
            waiting = []
            waitingSeconds = 0
            listener = nil
        }
    }

    /// The same sound in a buffer of its own.
    static func copy(of buffer: AVAudioPCMBuffer) -> AVAudioPCMBuffer? {
        guard let copy = AVAudioPCMBuffer(pcmFormat: buffer.format, frameCapacity: max(buffer.frameLength, 1)) else {
            return nil
        }
        copy.frameLength = buffer.frameLength
        let from = UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: buffer.audioBufferList))
        let to = UnsafeMutableAudioBufferListPointer(copy.mutableAudioBufferList)
        for (source, target) in zip(from, to) {
            guard let bytes = source.mData, let place = target.mData else { continue }
            memcpy(place, bytes, Int(min(source.mDataByteSize, target.mDataByteSize)))
        }
        return copy
    }

    private static func seconds(of buffer: AVAudioPCMBuffer) -> Double {
        Double(buffer.frameLength) / buffer.format.sampleRate
    }
}
