import SwiftUI

/// The game: the story scrolls up, the hero's move is typed or spoken at the bottom,
/// and the narrator reads the master's lines aloud.
struct GameView: View {
    let model: GameModel
    @State private var draft = InputDraft()
    @State private var voice = VoiceRecorder()
    @State private var showsHero = false
    @FocusState private var isWriting: Bool
    @Environment(\.scenePhase) private var scenePhase

    private var narrator: Narrator { model.narrator }

    var body: some View {
        NavigationStack {
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 18) {
                        ForEach(model.entries) { entry in
                            EntryView(entry: entry, isRead: narrator.reading == entry.id)
                                .id(entry.id)
                                .contextMenu {
                                    if Narrator.isStory(entry) {
                                        Button("Прочитать вслух", systemImage: "speaker.wave.2") { narrator.read(entry) }
                                    }
                                    Button("Скопировать", systemImage: "doc.on.doc") { UIPasteboard.general.string = entry.text }
                                }
                        }
                        if let pending = model.pending {
                            EntryView(entry: GameEntry(id: -1, kind: "player", text: pending, clock: model.clock), isRead: false)
                            HStack(spacing: 8) {
                                ProgressView()
                                Text("Мир отвечает…").foregroundStyle(.secondary)
                            }
                            .id("waiting")
                        } else if model.isLoading && model.entries.isEmpty {
                            ProgressView("Муза вспоминает…").frame(maxWidth: .infinity).padding(.top, 80)
                        }
                        if let failure = model.failure {
                            Label(failure, systemImage: "exclamationmark.triangle")
                                .foregroundStyle(.red)
                                .font(.footnote)
                        }
                    }
                    .padding(.horizontal, 20)
                    .padding(.vertical, 16)
                }
                .scrollDismissesKeyboard(.interactively)
                .onChange(of: model.entries.count) { scrollDown(proxy) }
                .onChange(of: model.pending) { scrollDown(proxy) }
            }
            .background(Color.parchment)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button(narrator.isOn ? "Чтец включён" : "Чтец выключен",
                           systemImage: narrator.isOn ? "speaker.wave.2.fill" : "speaker.slash") {
                        narrator.isOn.toggle()
                    }
                }
                ToolbarItem(placement: .principal) {
                    VStack(spacing: 0) {
                        Text(model.place.isEmpty ? "Одиссея" : model.place).font(.headline)
                        Text(model.clock).font(.caption).foregroundStyle(.secondary)
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Герой", systemImage: "person.crop.circle") { showsHero = true }
                }
            }
            .navigationBarTitleDisplayMode(.inline)
            .safeAreaInset(edge: .bottom) {
                GameInput(model: model, voice: voice, draft: draft, focus: $isWriting, onSend: send)
            }
            .sheet(isPresented: $showsHero) { hero }
        }
        .task {
            voice.prepare()
            await model.refresh()
        }
        .onChange(of: scenePhase) { _, phase in
            switch phase {
            case .active:
                voice.prepare()
                Task { await model.refresh() }
            case .background:
                narrator.stop()
            default:
                break
            }
        }
    }

    /// Sends the move: the field empties and folds, the keyboard goes away. If the move does not
    /// reach the master, the words come back to the field.
    private func send(_ move: String) {
        isWriting = false
        draft.write("")
        // The keyboard may still put back a word it was suggesting; empty once more after it.
        DispatchQueue.main.async { draft.write("") }
        Task {
            if await !model.act(move), draft.isEmpty { draft.write(move) }
        }
    }

    private var hero: some View {
        NavigationStack {
            List {
                Section("Состояние") { Text(model.condition) }
                Section("При себе") {
                    ForEach(model.inventory, id: \.self) { Text($0) }
                }
                if !model.reputation.isEmpty {
                    Section("Молва") {
                        ForEach(model.reputation, id: \.self) { rumor in
                            VStack(alignment: .leading, spacing: 2) {
                                Text(rumor.who.capitalized).font(.subheadline.weight(.semibold))
                                Text(rumor.view).foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            }
            .navigationTitle("Странник")
            .navigationBarTitleDisplayMode(.inline)
        }
        .presentationDetents([.medium, .large])
    }

    private func scrollDown(_ proxy: ScrollViewProxy) {
        withAnimation {
            if model.pending != nil {
                proxy.scrollTo("waiting", anchor: .bottom)
            } else if let last = model.entries.last {
                proxy.scrollTo(last.id, anchor: .top)
            }
        }
    }
}

private struct EntryView: View {
    let entry: GameEntry
    let isRead: Bool

    var body: some View {
        switch entry.kind {
        case "player":
            Text(entry.text)
                .font(.body.italic())
                .foregroundStyle(.tint)
                .frame(maxWidth: .infinity, alignment: .trailing)
                .multilineTextAlignment(.trailing)
        case "away":
            VStack(alignment: .leading, spacing: 6) {
                Label("Пока тебя не было · \(entry.clock)", systemImage: isRead ? "speaker.wave.2.fill" : "hourglass")
                    .font(.caption).foregroundStyle(.secondary)
                Text(entry.text).font(.system(.body, design: .serif))
            }
            .padding(12)
            .background(.thinMaterial, in: .rect(cornerRadius: 12))
        case "dream":
            VStack(alignment: .leading, spacing: 6) {
                Label("Дурной сон", systemImage: isRead ? "speaker.wave.2.fill" : "moon.zzz").font(.caption).foregroundStyle(.secondary)
                Text(entry.text).font(.system(.body, design: .serif).italic()).foregroundStyle(.secondary)
            }
        default:
            Text(entry.text)
                .font(.system(.body, design: .serif))
                .lineSpacing(4)
                .padding(.leading, isRead ? 10 : 0)
                .overlay(alignment: .leading) {
                    if isRead {
                        Capsule().fill(.tint).frame(width: 3)
                    }
                }
                .animation(.easeInOut(duration: 0.2), value: isRead)
        }
    }
}

private extension Color {
    static let parchment = Color(light: Color(red: 0.97, green: 0.94, blue: 0.87), dark: Color(red: 0.11, green: 0.10, blue: 0.09))

    init(light: Color, dark: Color) {
        self.init(uiColor: UIColor { $0.userInterfaceStyle == .dark ? UIColor(dark) : UIColor(light) })
    }
}
