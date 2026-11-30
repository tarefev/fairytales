import SwiftUI

/// The input at the bottom of the game, taken from Daysnap's day screen as it is (2026-11-30),
/// without what was about food: no plus, no camera, no pictures, videos or files.
///
/// Hold the microphone to speak; a short tap keeps listening without holding. While held, the
/// finger chooses what letting go does: in the right half of the input it sends, in the left
/// half it stops and keeps the words, outside the input it throws them away. The words come in
/// as they are heard; once listening stops, the whole recording goes to our server for a clean
/// second pass. The send arrow at the end sends; while listening it stops and sends.
struct GameInput: View {
    let model: GameModel
    let voice: VoiceRecorder
    let draft: InputDraft
    let focus: FocusState<Bool>.Binding
    /// Sends the move. False when it did not go, so the words stay.
    let onSend: (String) -> Void

    @State private var voiceMode = VoiceMode.off
    @State private var holdZone = HoldZone.send
    @State private var inputSize = CGSize.zero
    @State private var pressing = false
    @State private var holdTimer: Task<Void, Never>?
    @State private var pressPoint = CGPoint.zero
    @State private var openness: CGFloat = 0
    @State private var isTyping = false
    @State private var textBeforeVoice = ""
    @State private var transcription: Task<Void, Never>?
    @State private var notice: InputNotice?

    private var text: String { draft.text }

    var body: some View {
        VStack(spacing: 6) {
            if let failure = voice.failure {
                Text(failure.gluedShortWords)
                    .font(.footnote)
                    .foregroundStyle(Palette.orange)
                    .transition(.fadeIn)
            }
            InputLayout(isExpanded: isInputOpen, openness: openness, waveOverlap: voiceMode == .holding ? InputSize.place + 4 + InputSize.waveGap - InputSize.heldWaveGap : 0) {
                leadingButton
                field
                trailingButton
                voiceLine
            }
            .animation(cardAnimation, value: openness)
            .transaction { $0.animation = nil }
            .clipped()
            // The holding finger is measured against the input: its halves and its edges.
            .coordinateSpace(.named("input"))
            .onGeometryChange(for: CGSize.self) { $0.size } action: { inputSize = $0 }
            // The empty white belongs to the field: a finger that misses the line still writes.
            .background {
                Color.clear
                    .contentShape(.rect)
                    .onTapGesture(coordinateSpace: .local, perform: tappedWhite(at:))
            }
            .background(Palette.input, in: .rect(cornerRadius: InputSize.height / 2))
            .shadow(color: Palette.inputShadow, radius: 14, y: 3)
            .overlay {
                RoundedRectangle(cornerRadius: InputSize.height / 2)
                    .strokeBorder(Palette.inputEdge, lineWidth: 1)
                    .allowsHitTesting(false)
            }
            .padding(.horizontal)
            .padding(.bottom, 8)
        }
        .padding(.top, 4)
        .animation(.default, value: voice.isRecording)
        .onChange(of: isInputOpen) { _, open in
            withAnimation(cardAnimation) { openness = open ? 1 : 0 }
        }
        .onChange(of: focus.wrappedValue) { _, writing in
            isTyping = writing
            if writing, notice == .didNotCatch { notice = nil }
        }
        .onChange(of: voice.failure) { _, failure in
            guard failure != nil else { return }
            voiceMode = .off
            draft.write(textBeforeVoice)
        }
    }

    // MARK: - The parts

    /// Left in the input: a way out while listening hands-free and transcribing; while the
    /// microphone is held, what letting go will do on the left side: a stop in the left half,
    /// a red cross outside the input, a pale stop otherwise. Nothing while the voice rests.
    private var leadingButton: some View {
        ZStack {
            if voiceMode == .holding {
                roundIcon(
                    holdZone == .cancel ? "Close" : "Stop",
                    colour: Palette.onColour,
                    circle: holdZone == .cancel ? Palette.red : holdZone == .stop ? Palette.send : Palette.sendOff
                )
                .scaleEffect(holdZone == .send ? 1 : InputSize.held / InputSize.circle)
                .animation(.smooth(duration: 0.15), value: holdZone)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
                .transition(.identity)
            } else if voiceMode == .handsFree || voiceMode == .transcribing {
                Button {
                    stopSpeaking(.throwAway)
                } label: {
                    roundIcon("Close")
                        .catchesTouches(in: leftTouch)
                }
                .givesBackRoom(of: leftTouch)
                .accessibilityLabel("Выбросить запись")
                .transition(.identity)
            }
        }
    }

    /// The wave while listening, then "Расшифровываю…" while the clean text is on its way.
    private var voiceLine: some View {
        ZStack(alignment: .leading) {
            switch voiceMode {
            case .handsFree:
                RecorderWave(voice: voice, colour: Palette.icon)
                    .transition(.fadeIn)
            case .holding:
                holdLine
                    .transition(.identity)
                HStack(spacing: InputSize.heldWaveGap) {
                    holdLine
                        .hidden()
                    RecorderWave(voice: voice, colour: Palette.icon)
                }
                .transition(.fadeIn)
            case .transcribing:
                voiceWords("Расшифровываю…", colour: Palette.icon)
                    .transition(.fadeIn)
            case .off:
                if let notice {
                    voiceWords(notice.words, ifRoom: notice.longer, colour: Palette.red, icon: "Alert")
                        .transition(.identity)
                } else {
                    Color.clear
                }
            }
        }
        .animation(.default, value: voiceMode)
        .allowsHitTesting(false)
        .task(id: notice) {
            guard notice != nil else { return }
            try? await Task.sleep(for: .seconds(3))
            guard !Task.isCancelled else { return }
            notice = nil
        }
    }

    private func voiceWords(_ words: String, ifRoom longer: String? = nil, colour: Color, icon: String? = nil) -> some View {
        HStack(spacing: 4) {
            if let icon {
                Image(icon)
                    .resizable()
                    .frame(width: InputSize.notice, height: InputSize.notice)
            }
            ViewThatFits(in: .horizontal) {
                if let longer {
                    Text(longer.gluedShortWords)
                }
                Text(words.gluedShortWords)
            }
            .font(.subheadline)
        }
        .foregroundStyle(colour)
        .padding(.leading, InputSize.wordsGap - InputSize.waveGap)
        .padding(.trailing, -InputSize.waveGap)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }

    private var holdLine: some View {
        Text(holdZone.line)
            .font(.subheadline)
            .foregroundStyle(Palette.icon)
            .fixedSize()
            .padding(.leading, InputSize.wordsGap - InputSize.waveGap)
    }

    private var field: some View {
        InputField(
            draft: draft,
            voice: voice,
            takesTyping: voiceMode == .off,
            isReadOnly: voiceMode == .handsFree || voiceMode == .transcribing,
            prompt: showsHint ? fieldHint : Text(verbatim: ""),
            hint: "Что ты делаешь?",
            isOpen: isInputOpen,
            runUp: InputSize.fieldFromTop - 1,
            runUpSides: InputSize.textInset - 1,
            runUpCorner: InputSize.height / 2 - 1,
            height: InputSize.height,
            focus: focus,
            onHeard: { heard in
                guard voice.isRecording else { return }
                draft.write(withHeard(heard))
            },
            onSubmit: sendFromKeyboard
        )
    }

    private var cardAnimation: Animation { .easeIn(duration: 0.1) }

    private var showsHint: Bool {
        voiceMode == .off && (notice == nil || isInputOpen)
    }

    private var fieldHint: Text {
        let hint = "Что ты делаешь?"
        let words: Text
        if isInputOpen {
            let space = (" " as NSString).size(withAttributes: [.font: UIFont.preferredFont(forTextStyle: .body)]).width
            words = Text("\(Text(verbatim: " ").kerning(InputSize.hintFromCaret - space))\(hint)")
        } else {
            words = Text(hint)
        }
        return words.foregroundStyle(Palette.tertiaryText)
    }

    /// The keyboard's Send key does what the arrow does: while listening it stops and sends.
    private func sendFromKeyboard() {
        switch voiceMode {
        case .off: send(text)
        case .handsFree, .transcribing: stopSpeaking(.send)
        case .holding: break
        }
    }

    /// Right in the input: the microphone, the stop while listening hands-free, or an empty
    /// place while the clean text is on its way; and the send arrow always at the very end.
    private var trailingButton: some View {
        HStack(spacing: 4) {
            ZStack {
                switch voiceMode {
                case .handsFree:
                    Button {
                        stopSpeaking(.keep)
                    } label: {
                        roundIcon("Stop")
                            .catchesTouches(in: microphoneTouch)
                    }
                    .givesBackRoom(of: microphoneTouch)
                    .accessibilityLabel("Остановить")
                    .transition(.identity)
                case .transcribing:
                    Color.clear
                        .frame(width: InputSize.place, height: InputSize.place)
                        .accessibilityHidden(true)
                case .off, .holding:
                    microphone
                        .transition(.identity)
                }
            }
            let canSend = !model.isBusy && (voiceMode == .handsFree || voiceMode == .transcribing || draft.hasWords)
            let lit = voiceMode == .holding ? holdZone == .send : canSend
            let big = voiceMode == .holding && holdZone == .send
            Button {
                if voiceMode == .handsFree || voiceMode == .transcribing {
                    stopSpeaking(.send)
                } else {
                    send(text)
                }
            } label: {
                Image("ArrowUp")
                    .resizable()
                    .frame(width: InputSize.icon, height: InputSize.icon)
                    .foregroundStyle(Palette.onColour)
                    .frame(width: InputSize.circle, height: InputSize.circle)
                    .background(lit ? Palette.send : Palette.sendOff, in: .circle)
                    .animation(.smooth(duration: 0.15), value: holdZone)
                    .animation(lit ? .default : nil, value: voiceMode)
                    .frame(width: InputSize.place, height: InputSize.place)
                    .catchesTouches(in: arrowTouch)
            }
            .givesBackRoom(of: arrowTouch)
            .scaleEffect(big ? InputSize.held / InputSize.circle : 1)
            .animation(.smooth(duration: 0.15), value: holdZone)
            .animation(big ? .default : nil, value: voiceMode)
            .accessibilityLabel("Отправить ход")
            .disabled(!canSend || voiceMode == .holding)
        }
    }

    private func roundIcon(_ name: String, lowered: CGFloat = 0, colour: Color = Palette.icon, circle: Color = Palette.button) -> some View {
        Image(name)
            .resizable()
            .frame(width: InputSize.icon, height: InputSize.icon)
            .offset(y: lowered)
            .foregroundStyle(colour)
            .frame(width: InputSize.circle, height: InputSize.circle)
            .background(circle, in: .circle)
            .frame(width: InputSize.place, height: InputSize.place)
    }

    private var leftTouch: EdgeInsets { touch(leading: InputSize.inset, trailing: InputSize.wordsGap / 2) }
    private var microphoneTouch: EdgeInsets { touch(leading: InputSize.wordsGap / 2, trailing: 2) }
    private var arrowTouch: EdgeInsets { touch(leading: 2, trailing: InputSize.inset) }

    private func touch(leading: CGFloat, trailing: CGFloat) -> EdgeInsets {
        EdgeInsets(top: isInputOpen ? 0 : InputSize.inset, leading: leading, bottom: InputSize.inset, trailing: trailing)
    }

    /// A tap on the input's white that no button took: the field's, unless the voice is at work.
    private func tappedWhite(at point: CGPoint) {
        guard voiceMode == .off else { return }
        let rowHeight = isInputOpen ? InputSize.place + InputSize.inset : InputSize.height
        let rightStart = inputSize.width - (2 * InputSize.place + 4 + InputSize.inset + InputSize.wordsGap / 2)
        if point.y >= inputSize.height - rowHeight, point.x > rightStart { return }
        focus.wrappedValue = true
    }

    /// The card opens with the keyboard, and with the first character in the field, typed or heard.
    private var isInputOpen: Bool {
        isTyping || !draft.isEmpty
    }

    // MARK: - The microphone

    /// Hold to speak; a short tap keeps listening without holding. The microphone goes invisible
    /// while held, but stays under the finger: removed, it would take the touch with it.
    private var microphone: some View {
        roundIcon("Microphone", lowered: 1)
            .opacity(voiceMode == .holding ? 0 : 1)
            .catchesTouches(in: microphoneTouch)
            .accessibilityLabel("Держи, чтобы сказать")
            .gesture(
                DragGesture(minimumDistance: 0, coordinateSpace: .named("input"))
                    .onChanged { drag in
                        pressPoint = drag.location
                        if voiceMode == .holding {
                            holdZone = zone(at: drag.location)
                        } else if voiceMode == .off, !pressing {
                            pressing = true
                            notice = nil
                            holdTimer = Task {
                                try? await Task.sleep(for: .seconds(0.4))
                                guard !Task.isCancelled, pressing, voiceMode == .off else { return }
                                startListening(.holding)
                                holdZone = zone(at: pressPoint)
                            }
                        }
                    }
                    .onEnded { _ in
                        let wasPressing = pressing
                        pressing = false
                        holdTimer?.cancel()
                        holdTimer = nil
                        if voiceMode == .holding {
                            switch holdZone {
                            case .send: stopSpeaking(.send)
                            case .stop: stopSpeaking(.keep)
                            case .cancel: stopSpeaking(.throwAway)
                            }
                        } else if wasPressing, voiceMode == .off {
                            startListening(.handsFree)
                        }
                    }
            )
            .givesBackRoom(of: microphoneTouch)
    }

    private func startListening(_ mode: VoiceMode) {
        model.narrator.stop()
        voiceMode = mode
        notice = nil
        holdZone = .send
        textBeforeVoice = text
        Task { await voice.start() }
    }

    /// The right half of the input sends, the left half stops, anywhere outside it cancels.
    private func zone(at point: CGPoint) -> HoldZone {
        guard CGRect(origin: .zero, size: inputSize).contains(point) else { return .cancel }
        return point.x < inputSize.width / 2 ? .stop : .send
    }

    private enum HoldZone {
        case send, stop, cancel

        var line: String {
            switch self {
            case .send: "Отпусти — отправить"
            case .stop: "Отпусти — оставить"
            case .cancel: "Отпусти — отменить"
            }
        }
    }

    private enum VoiceMode {
        case off
        /// The finger is still on the microphone.
        case holding
        /// Listening carries on after a short tap.
        case handsFree
        /// Stopped; the recording has gone to our server for a careful second pass.
        case transcribing
    }

    /// How listening ends: thrown away, kept in the field to fix, or sent straight away.
    private enum VoiceEnd {
        case throwAway, keep, send
    }

    private func stopSpeaking(_ end: VoiceEnd) {
        let wasTranscribing = voiceMode == .transcribing
        notice = nil
        transcription?.cancel()
        transcription = nil
        switch end {
        case .throwAway:
            voiceMode = .off
            Task {
                await voice.cancel()
                voice.discardRecording()
                draft.write(textBeforeVoice)
            }
        case .send:
            // The move goes with the clean words: the master hears them once, so they should be right.
            voiceMode = .transcribing
            transcription = Task {
                if !wasTranscribing {
                    draft.write(withHeard(await voice.stop()))
                }
                if let audio = voice.takeRecording(),
                   let clean = try? await model.client.transcribe(audio: audio),
                   !clean.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    draft.write(withHeard(clean))
                }
                guard !Task.isCancelled else { return }
                voiceMode = .off
                if draft.hasWords {
                    send(text)
                } else {
                    tellTranscribingFailed()
                }
            }
        case .keep:
            voiceMode = .transcribing
            let shown = text
            transcription = Task {
                let heard = await voice.stop()
                guard voiceMode == .transcribing, text == shown else {
                    voice.discardRecording()
                    return
                }
                draft.write(withHeard(heard))
                let noDraft = heard.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                guard let audio = voice.takeRecording() else {
                    noDraft ? tellTranscribingFailed() : (voiceMode = .off)
                    return
                }
                let clean = try? await model.client.transcribe(audio: audio)
                guard !Task.isCancelled, voiceMode == .transcribing else { return }
                if let clean, !clean.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    draft.write(withHeard(clean))
                    voiceMode = .off
                } else if noDraft {
                    tellTranscribingFailed()
                } else {
                    voiceMode = .off
                }
            }
        }
    }

    private func tellTranscribingFailed() {
        voiceMode = .off
        notice = .didNotCatch
    }

    private func withHeard(_ heard: String) -> String {
        [textBeforeVoice, heard].filter { !$0.isEmpty }.joined(separator: " ")
    }

    private func send(_ words: String) {
        let move = words.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !move.isEmpty, !model.isBusy else { return }
        textBeforeVoice = ""
        onSend(move)
    }

    private enum InputNotice {
        case didNotCatch
        var words: String { "Не расслышал" }
        var longer: String? { "Не расслышал. Скажи ещё раз." }
    }
}

// MARK: - The field and its words

/// What is written in the input's field, kept apart from the screen: only what reads the words
/// is drawn again for a new word, typed or heard (from Daysnap, 2026-11-17).
@Observable
final class InputDraft {
    private(set) var text = ""
    private(set) var isEmpty = true
    private(set) var hasWords = false

    func write(_ words: String) {
        text = words
        if isEmpty != words.isEmpty { isEmpty = words.isEmpty }
        let some = !words.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        if hasWords != some { hasWords = some }
    }
}

/// The input's field as a view of its own: it alone reads the words.
struct InputField: View {
    let draft: InputDraft
    let voice: VoiceRecorder
    let takesTyping: Bool
    let isReadOnly: Bool
    let prompt: Text
    let hint: String
    let isOpen: Bool
    let runUp: CGFloat
    let runUpSides: CGFloat
    let runUpCorner: CGFloat
    let height: CGFloat
    let focus: FocusState<Bool>.Binding
    let onHeard: (String) -> Void
    let onSubmit: () -> Void

    var body: some View {
        TextField(text: typed, prompt: prompt, axis: .vertical) {
            Text(hint)
        }
        .lineLimit(1 ... 7)
        .textFieldStyle(.plain)
        .foregroundStyle(Palette.text)
        .tint(isOpen ? Palette.text : Palette.text.opacity(0))
        .background(WordsRunUp(extra: runUp, sides: runUpSides, corner: runUpCorner, words: draft.text))
        .padding(.vertical, 12)
        .frame(minHeight: height)
        .focused(focus)
        .disabled(isReadOnly)
        .submitLabel(.send)
        .onSubmit(onSubmit)
        .onChange(of: voice.text) { _, heard in
            onHeard(heard)
        }
    }

    private var typed: Binding<String> {
        Binding(
            get: { draft.text },
            set: { typing in
                guard takesTyping else { return }
                draft.write(typing)
            }
        )
    }
}

// MARK: - Sizes, colours and the layout (from Daysnap)

nonisolated private enum InputSize {
    static let height: CGFloat = 48
    static let inset: CGFloat = 4
    static let place: CGFloat = height - 2 * inset
    static let circle: CGFloat = place - 4
    static let held: CGFloat = place
    static let wordsGap: CGFloat = 8
    static let waveGap: CGFloat = 4
    static let heldWaveGap: CGFloat = 6
    static let hintFromCaret: CGFloat = 2
    static let icon: CGFloat = 20
    static let notice: CGFloat = 16
    static let textInset: CGFloat = inset + (place - circle) / 2 + 4
    static let fieldFromTop: CGFloat = 14
}

enum Palette {
    static let button = Color(white: 0.94)
    static let input = Color(white: 1)
    static let inputEdge = Color(white: 0.92)
    static let inputShadow = Color(white: 0, opacity: 0.07)
    static let text = Color(red: 43 / 255, green: 27 / 255, blue: 22 / 255)
    static let tertiaryText = Color(red: 60 / 255, green: 60 / 255, blue: 67 / 255, opacity: 0.3)
    static let red = Color(red: 1, green: 59 / 255, blue: 48 / 255)
    static let orange = Color(red: 1, green: 149 / 255, blue: 0)
    static let onColour = Color(white: 1)
    static let icon = Color(red: 98 / 255, green: 86 / 255, blue: 83 / 255)
    static let iconOff = Color(red: 195 / 255, green: 190 / 255, blue: 189 / 255)
    static let send = Color(red: 254 / 255, green: 138 / 255, blue: 4 / 255)
    static let sendOff = Color(red: 1, green: 0.84, blue: 0.655)
}

private extension View {
    func catchesTouches(in margin: EdgeInsets) -> some View {
        padding(margin).contentShape(.rect)
    }

    func givesBackRoom(of margin: EdgeInsets) -> some View {
        padding(EdgeInsets(top: -margin.top, leading: -margin.leading, bottom: -margin.bottom, trailing: -margin.trailing))
    }
}

extension AnyTransition {
    /// Fades in when it comes, gone at once when it goes.
    static var fadeIn: AnyTransition {
        .asymmetric(insertion: .opacity, removal: .identity)
    }
}

/// Places the input's parts: the left button, the words, the right buttons, and the wave or the
/// line about the voice. Folded, one row; open, the words across the top and the buttons under them.
private struct InputLayout: Layout {
    var isExpanded: Bool
    var openness: CGFloat
    var waveOverlap: CGFloat = 0

    var animatableData: CGFloat {
        get { openness }
        set { openness = newValue }
    }

    struct Cache {
        var folded = InputSize.height
        var open = InputSize.height
    }

    private let button = InputSize.place
    private let inset = InputSize.inset
    private let gap = InputSize.wordsGap
    private let waveGap = InputSize.waveGap
    private let textInset = InputSize.textInset
    private let rowLift: CGFloat = 2
    private let topExtra: CGFloat = 2

    func makeCache(subviews: Subviews) -> Cache { Cache() }
    func updateCache(_ cache: inout Cache, subviews: Subviews) {}

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout Cache) -> CGSize {
        let width = proposal.replacingUnspecifiedDimensions().width
        let folded = isExpanded ? cache.folded : foldedHeight(in: width, subviews)
        let open = isExpanded ? openHeight(in: width, subviews) : cache.open
        return CGSize(width: width, height: folded + (open - folded) * openness)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout Cache) {
        let leading = widthOf(subviews[0]), trailing = widthOf(subviews[2])
        let left = ProposedViewSize(width: leading, height: button)
        let right = ProposedViewSize(width: trailing, height: button)
        let between = ProposedViewSize(width: bounds.width - 2 * inset - leading - trailing - 2 * waveGap + waveOverlap, height: button)
        if isExpanded {
            let width = bounds.width - 2 * textInset
            let words = subviews[1].sizeThatFits(ProposedViewSize(width: width, height: nil)).height
            cache.open = openHeight(words: words)
            let top = bounds.maxY - cache.open
            subviews[1].place(at: CGPoint(x: bounds.minX + textInset, y: top + topExtra), anchor: .topLeading, proposal: ProposedViewSize(width: width, height: words))
            let row = bounds.maxY - inset - button
            subviews[0].place(at: CGPoint(x: bounds.minX + inset, y: row), anchor: .topLeading, proposal: left)
            subviews[2].place(at: CGPoint(x: bounds.maxX - inset - trailing, y: row), anchor: .topLeading, proposal: right)
            subviews[3].place(at: CGPoint(x: bounds.minX + inset + leading + waveGap, y: row), anchor: .topLeading, proposal: between)
        } else {
            let width = foldedWidth(in: bounds.width, subviews)
            let words = subviews[1].sizeThatFits(ProposedViewSize(width: width, height: nil)).height
            cache.folded = max(words, button + 2 * inset)
            let middle = bounds.maxY - cache.folded / 2
            subviews[0].place(at: CGPoint(x: bounds.minX + inset, y: middle), anchor: .leading, proposal: left)
            let row = CGPoint(x: bounds.minX + inset + leading + gap, y: middle - words / 2)
            let open = CGPoint(x: bounds.minX + textInset, y: bounds.maxY - cache.open + topExtra)
            let place = CGPoint(x: row.x + (open.x - row.x) * openness, y: row.y + (open.y - row.y) * openness)
            subviews[1].place(at: place, anchor: .topLeading, proposal: ProposedViewSize(width: width, height: words))
            subviews[2].place(at: CGPoint(x: bounds.maxX - inset - trailing, y: middle), anchor: .leading, proposal: right)
            subviews[3].place(at: CGPoint(x: bounds.minX + inset + leading + waveGap, y: middle), anchor: .leading, proposal: between)
        }
    }

    private func openHeight(in width: CGFloat, _ subviews: Subviews) -> CGFloat {
        openHeight(words: subviews[1].sizeThatFits(ProposedViewSize(width: width - 2 * textInset, height: nil)).height)
    }

    private func openHeight(words: CGFloat) -> CGFloat {
        topExtra + words - rowLift + button + inset
    }

    private func foldedHeight(in width: CGFloat, _ subviews: Subviews) -> CGFloat {
        let words = subviews[1].sizeThatFits(ProposedViewSize(width: foldedWidth(in: width, subviews), height: nil)).height
        return max(words, button + 2 * inset)
    }

    private func widthOf(_ subview: LayoutSubview) -> CGFloat {
        subview.sizeThatFits(.unspecified).width
    }

    private func foldedWidth(in width: CGFloat, _ subviews: Subviews) -> CGFloat {
        width - 2 * inset - widthOf(subviews[0]) - widthOf(subviews[2]) - 2 * gap
    }
}
