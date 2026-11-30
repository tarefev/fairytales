import SwiftUI

/// The voice drawn as it comes in: rounded bars on a tape that runs left at a steady speed,
/// the newest at the right edge, each as tall as that moment was loud.
///
/// Every bar has a fixed spot on the tape, 5 points from the next, set by its number, and the
/// tape moves by the clock, not by when the sound arrives. The microphone hands sound over in
/// uneven bursts; this way the bursts can't make the newest bars bump into each other.
/// The tape starts with the recording: to the left of its first bar there is nothing, and the
/// wave fills its place from the right as the tape rides in. A quiet moment is a dot.
struct WaveformView: View {
    /// Oldest first, numbered in a row from 0.
    var levels: [VoiceRecorder.Level]
    /// When the first bar arrived, and how much sound each bar stands for.
    var startedAt: Date?
    var barDuration: TimeInterval
    var colour: Color

    private let bar: CGFloat = 3
    private let gap: CGFloat = 2
    /// The height a level of 1 reaches; louder sound goes taller.
    private let tallest: CGFloat = 32
    /// No bar reaches further than this from the wave's middle, above or below: it is the
    /// input's bottom edge, and the top keeps the same distance for symmetry.
    private let limit: CGFloat = 24
    /// From here out from the middle a bar fades, evenly, until it is gone at ``limit``.
    private let mist: CGFloat = 12
    /// How many bars, past the end dot, round the wave off: their height shrinks along a parabola
    /// to the dot, so a bar rides in from a point and leaves into one.
    private let roundedBars: CGFloat = 5
    /// A bar shows up this many bars after it was heard, so it has always arrived in time.
    private let delay: Double = 1
    /// The tape runs this many bars past the right edge: a bar is born out of sight and rides
    /// in already grown, instead of appearing in front of the person.
    private let offstage: Double = 1

    var body: some View {
        TimelineView(.animation) { timeline in
            Canvas { context, size in
                let step = bar + gap
                let position = tape(at: timeline.date)
                let newest = Int(position.rounded(.down))
                let count = Int(size.width / step) + 2
                // Nothing before the first bar: the left stays empty until the tape gets there.
                for index in stride(from: newest, to: max(newest - count, -1), by: -1) {
                    let x = size.width - bar - CGFloat(position - Double(index) - offstage) * step
                    let edge = distanceToEdge(of: x + bar / 2, in: size.width)
                    let height = min(2 * limit, max(bar, CGFloat(value(at: index)) * tallest * rounding(edge)))
                    let rect = CGRect(x: x, y: (size.height - height) / 2, width: bar, height: height)
                    context.fill(Path(roundedRect: rect, cornerRadius: bar / 2), with: .color(colour.opacity(fading(edge))))
                }
            }
            // A bar is sharp within ``mist`` of the middle and fades evenly into a mist beyond,
            // gone at ``limit``, above and below.
            .mask {
                GeometryReader { geometry in
                    let height = max(geometry.size.height, 1)
                    let middle = height / 2
                    LinearGradient(
                        stops: [
                            .init(color: .clear, location: 0),
                            .init(color: .clear, location: (middle - limit) / height),
                            .init(color: .black, location: (middle - mist) / height),
                            .init(color: .black, location: (middle + mist) / height),
                            .init(color: .clear, location: (middle + limit) / height),
                            .init(color: .clear, location: 1),
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                }
            }
            // The canvas reaches past the wave's place, so a loud bar has room up to ``limit``.
            .padding(.vertical, -limit)
        }
        // Cut at the left and right ends only.
        .clipShape(EndsOnly())
        .accessibilityHidden(true)
    }

    /// How far a bar's centre is from the nearer end of the wave.
    private func distanceToEdge(of centre: CGFloat, in width: CGFloat) -> CGFloat {
        min(max(centre, 0), max(width - centre, 0))
    }

    /// The outermost bar at each end is always a dot. Past it, the height rises along
    /// a parabola over ``roundedBars`` to the wave's full body.
    private func rounding(_ edge: CGFloat) -> CGFloat {
        let step = bar + gap
        let along = min(max((edge - step) / (roundedBars * step), 0), 1)
        return along * (2 - along)
    }

    /// The end dot dissolves as it nears the edge: it appears out of nothing on the right
    /// and fades into nothing on the left.
    private func fading(_ edge: CGFloat) -> Double {
        Double(min(max(edge / (bar + gap), 0), 1))
    }

    /// Where the tape is, in bars since the first one was heard.
    private func tape(at date: Date) -> Double {
        guard let startedAt, barDuration > 0 else { return -delay }
        return date.timeIntervalSince(startedAt) / barDuration - delay
    }

    private func value(at index: Int) -> Float {
        guard let first = levels.first?.id else { return 0 }
        let offset = index - first
        return levels.indices.contains(offset) ? levels[offset].value : 0
    }
}

/// The wave of the recording under way. It reads the recorder's bars in its own body, so a new
/// bar, ten times a second, redraws the wave alone. Read by the day screen, every bar redrew the
/// whole day, its panel and its list, and the wave lost about one frame in four (measured on the
/// owner's phone, 2026-11-13: 47 frames a second instead of 60).
struct RecorderWave: View {
    let voice: VoiceRecorder
    var colour: Color

    var body: some View {
        WaveformView(levels: voice.levels, startedAt: voice.startedAt, barDuration: voice.barDuration, colour: colour)
    }
}

/// Cuts at the left and right edges and lets things stand out above and below.
nonisolated private struct EndsOnly: Shape {
    func path(in rect: CGRect) -> Path {
        Path(rect.insetBy(dx: 0, dy: -100))
    }
}

#Preview {
    WaveformView(
        levels: (0 ..< 60).map { VoiceRecorder.Level(id: $0, value: Float.random(in: 0 ... 1.6)) },
        startedAt: Date().addingTimeInterval(-6),
        barDuration: 0.1,
        colour: Color(white: 0.35)
    )
    .frame(width: 220, height: 40)
    .padding(40)
}

#Preview("Recorder, not listening") {
    RecorderWave(voice: VoiceRecorder(), colour: Color(white: 0.35))
        .frame(width: 220, height: 40)
        .padding(40)
}
