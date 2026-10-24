import Diary
import PhotosUI
import Recognition
import SwiftUI

/// The day report: what is left for today, what has been eaten, and the line to add more.
struct DayView: View {
    let model: DayModel
    @State private var text = ""
    @State private var picked: [PhotosPickerItem] = []
    @State private var isTakingPhoto = false
    @State private var isPickingPhotos = false
    @State private var voice = VoiceRecorder()
    @State private var voiceMode = VoiceMode.off
    @State private var textBeforeVoice = ""
    @State private var voiceStarted = Date()
    @FocusState private var isWriting: Bool

    var body: some View {
        NavigationStack {
            List {
                Section {
                    remaining
                        .listRowSeparator(.hidden)
                }
                if let failure = model.failure {
                    Section {
                        Label(failure, systemImage: "exclamationmark.triangle")
                            .foregroundStyle(.red)
                    }
                }
                entries
            }
            .listStyle(.plain)
            .navigationTitle(model.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { toolbar }
            .gesture(swipeBetweenDays)
            .safeAreaInset(edge: .bottom) { inputBar }
            .sheet(isPresented: $isTakingPhoto) {
                CameraPicker { data in model.attach(data) }
                    .ignoresSafeArea()
            }
            .photosPicker(
                isPresented: $isPickingPhotos,
                selection: $picked,
                maxSelectionCount: model.maxPhotos,
                matching: .images
            )
            .onChange(of: picked) { _, items in
                guard !items.isEmpty else { return }
                picked = []
                Task {
                    for item in items {
                        if let data = try? await item.loadTransferable(type: Data.self) {
                            model.attach(data)
                        }
                    }
                }
            }
        }
        .task { await model.load() }
    }

    // MARK: - The day

    private var remaining: some View {
        let totals = model.summary?.totals ?? NutrientTotals()
        let left = model.energyGoal - totals.energy
        return VStack(alignment: .leading, spacing: 8) {
            Text(left >= 0 ? "\(model.energy(left)) left" : "\(model.energy(-left)) over")
                .font(.largeTitle.weight(.semibold))
                .contentTransition(.numericText())
            Text("\(model.energy(totals.energy)) of \(model.energy(model.energyGoal))")
                .foregroundStyle(.secondary)
            HStack(spacing: 16) {
                macro("Protein", totals.protein)
                macro("Fat", totals.fat)
                macro("Carbs", totals.carbs)
            }
            .padding(.top, 4)
        }
        .padding(.vertical, 8)
    }

    private func macro(_ name: String, _ amount: Double) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(name)
                .font(.caption)
                .foregroundStyle(.secondary)
            Text(model.grams(amount))
                .monospacedDigit()
        }
    }

    @ViewBuilder
    private var entries: some View {
        let entries = model.summary?.entries ?? []
        if entries.isEmpty, model.inputs.isEmpty {
            Section {
                ContentUnavailableView(
                    "Nothing yet",
                    systemImage: "fork.knife",
                    description: Text("Write what you ate and it lands here.")
                )
                .listRowSeparator(.hidden)
            }
        } else {
            Section("Eaten") {
                ForEach(model.inputs) { input in
                    row(for: input)
                }
                ForEach(entries) { entry in
                    row(entry)
                        .swipeActions {
                            Button("Delete", systemImage: "trash", role: .destructive) {
                                Task { await model.delete(entry) }
                            }
                        }
                }
            }
        }
    }

    private func row(_ entry: FoodEntry) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text(entry.emoji ?? "🍽️")
            VStack(alignment: .leading, spacing: 2) {
                Text(entry.name)
                Text(model.details(of: entry))
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 12)
            Text(model.energy(entry.nutrients.energy ?? 0))
                .monospacedDigit()
                .foregroundStyle(.secondary)
        }
        .padding(.vertical, 2)
    }

    /// What the person sent, while it is being read or after it went wrong.
    private func row(for input: DiaryInput) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            switch input.state {
            case .pending:
                ProgressView().controlSize(.small)
            case .failed:
                Image(systemName: "exclamationmark.arrow.trianglehead.2.clockwise.rotate.90")
                    .foregroundStyle(.orange)
            case .done:
                Image(systemName: "text.bubble")
                    .foregroundStyle(.secondary)
            }
            if let photo = input.photos.first {
                thumbnail(model.photos.data(of: photo.fileName))
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(input.answer ?? (input.text.isEmpty ? "Photo" : input.text))
                    .foregroundStyle(input.answer == nil ? .secondary : .primary)
                if let failure = input.failure {
                    Text(failure)
                        .font(.footnote)
                        .foregroundStyle(.orange)
                }
            }
            Spacer(minLength: 12)
        }
        .padding(.vertical, 2)
        .contentShape(.rect)
        .onTapGesture {
            guard input.state == .failed else { return }
            Task { await model.retry(input) }
        }
        .swipeActions {
            Button("Dismiss", systemImage: "trash", role: .destructive) {
                Task { await model.dismiss(input) }
            }
        }
    }

    // MARK: - Writing

    private var inputBar: some View {
        VStack(spacing: 8) {
            if let failure = voice.failure {
                Text(failure)
                    .font(.footnote)
                    .foregroundStyle(.orange)
            }
            if let notice = model.notice {
                Text(notice)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .transition(.opacity)
            }
            if !model.attached.isEmpty {
                attachments
            }
            if voice.isRecording {
                Label("Listening", systemImage: "waveform")
                    .font(.footnote)
                    .foregroundStyle(.red)
                    .transition(.opacity)
            }
            // One row in every state: the words being heard have to stay in sight.
            HStack(spacing: 8) {
                if voiceMode == .handsFree {
                    Button("Stop", systemImage: "xmark.circle.fill") { stopSpeaking(send: false) }
                        .labelStyle(.iconOnly)
                        .font(.system(size: 24))
                        .foregroundStyle(.secondary)
                } else {
                    // Tap opens the camera, hold offers the library: the usual iOS pairing.
                    Menu {
                        if CameraPicker.isAvailable {
                            Button("Take a photo", systemImage: "camera") { isTakingPhoto = true }
                        }
                        Button("Choose a photo", systemImage: "photo.on.rectangle") { isPickingPhotos = true }
                    } label: {
                        Image(systemName: "camera")
                            .font(.system(size: 24))
                    } primaryAction: {
                        if CameraPicker.isAvailable {
                            isTakingPhoto = true
                        } else {
                            isPickingPhotos = true
                        }
                    }
                    .disabled(model.attached.count >= model.maxPhotos)
                }

                TextField(model.isToday ? "What did you eat?" : "Add to \(model.title.lowercased())", text: $text, axis: .vertical)
                    .lineLimit(1 ... 4)
                    .textFieldStyle(.plain)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                    .background(.fill.tertiary, in: .capsule)
                    .focused($isWriting)
                    .submitLabel(.send)
                    .onSubmit(send)

                if voiceMode == .handsFree {
                    Button("Send", systemImage: "arrow.up.circle.fill") { stopSpeaking(send: true) }
                        .labelStyle(.iconOnly)
                        .font(.system(size: 32))
                } else if hasSomethingToSend {
                    Button("Send", systemImage: "arrow.up.circle.fill", action: send)
                        .labelStyle(.iconOnly)
                        .font(.system(size: 32))
                } else {
                    microphone
                }
            }
            .padding(.horizontal)
            .padding(.bottom, 8)
        }
        .background(.bar)
        .animation(.default, value: model.notice)
        .animation(.default, value: voiceMode)
        .animation(.default, value: voice.isRecording)
        .onChange(of: voice.text) { _, heard in
            guard voice.isRecording else { return }
            text = [textBeforeVoice, heard].filter { !$0.isEmpty }.joined(separator: " ")
        }
        .onChange(of: voice.failure) { _, failure in
            guard failure != nil else { return }
            voiceMode = .off
            text = textBeforeVoice
        }
    }

    private var hasSomethingToSend: Bool {
        !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || !model.attached.isEmpty
    }

    /// Hold to speak and let go to send; a short tap keeps listening without holding.
    private var microphone: some View {
        Image(systemName: voice.isRecording ? "mic.circle.fill" : "mic.circle")
            .font(.system(size: 32))
            .foregroundStyle(voice.isRecording ? .red : .accentColor)
            .accessibilityLabel("Hold to speak")
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { _ in
                        guard voiceMode == .off else { return }
                        voiceMode = .holding
                        voiceStarted = Date()
                        textBeforeVoice = text
                        Task { await voice.start() }
                    }
                    .onEnded { drag in
                        guard voiceMode == .holding else { return }
                        // A finger moved away to the left means: forget it.
                        if drag.translation.width < -60 {
                            stopSpeaking(send: false)
                        } else if Date().timeIntervalSince(voiceStarted) < 0.4 {
                            // A tap, not a hold: keep listening with the hands free.
                            voiceMode = .handsFree
                        } else {
                            stopSpeaking(send: true)
                        }
                    }
            )
    }

    private enum VoiceMode {
        case off
        /// The finger is still on the microphone.
        case holding
        /// Listening carries on after a short tap.
        case handsFree
    }

    private func stopSpeaking(send shouldSend: Bool) {
        voiceMode = .off
        Task {
            if shouldSend {
                let heard = await voice.stop()
                text = [textBeforeVoice, heard].filter { !$0.isEmpty }.joined(separator: " ")
                if hasSomethingToSend {
                    send()
                }
            } else {
                await voice.cancel()
                text = textBeforeVoice
            }
        }
    }

    /// Photos picked but not sent yet.
    private var attachments: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 8) {
                ForEach(Array(model.attached.enumerated()), id: \.offset) { index, photo in
                    thumbnail(photo.jpeg)
                        .overlay(alignment: .topTrailing) {
                            Button("Remove", systemImage: "xmark.circle.fill") {
                                model.removeAttachment(at: index)
                            }
                            .labelStyle(.iconOnly)
                            .font(.title3)
                            .foregroundStyle(.white, .black.opacity(0.6))
                            .padding(2)
                        }
                }
            }
            .padding(.horizontal)
        }
        .scrollIndicators(.hidden)
        .frame(height: 72)
    }

    @ViewBuilder
    private func thumbnail(_ data: Data?) -> some View {
        if let data, let image = UIImage(data: data) {
            Image(uiImage: image)
                .resizable()
                .scaledToFill()
                .frame(width: 64, height: 64)
                .clipShape(.rect(cornerRadius: 10))
        }
    }

    private func send() {
        let sent = text
        text = ""
        isWriting = false
        Task { await model.send(sent) }
    }

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        ToolbarItem(placement: .topBarLeading) {
            Button("Day before", systemImage: "chevron.left") {
                Task { await model.showDayBefore() }
            }
        }
        ToolbarItem(placement: .topBarTrailing) {
            Button("Day after", systemImage: "chevron.right") {
                Task { await model.showDayAfter() }
            }
            .disabled(model.isToday)
        }
    }

    private var swipeBetweenDays: some Gesture {
        DragGesture(minimumDistance: 40)
            .onEnded { drag in
                guard abs(drag.translation.width) > abs(drag.translation.height) else { return }
                Task {
                    if drag.translation.width > 0 {
                        await model.showDayBefore()
                    } else {
                        await model.showDayAfter()
                    }
                }
            }
    }
}

#Preview {
    // swiftlint:disable:next force_try
    let folder = FileManager.default.temporaryDirectory.appending(path: "preview-photos")
    let model = try! DayModel(
        database: try! DiaryDatabase.inMemory(),
        photos: try! PhotoStore(directory: folder),
        client: nil
    )
    DayView(model: model)
}
