import SwiftUI

/// The game: the story scrolls up, the hero's move is typed at the bottom.
struct GameView: View {
    let model: GameModel
    @State private var text = ""
    @State private var showsHero = false
    @FocusState private var isWriting: Bool
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        NavigationStack {
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 18) {
                        ForEach(model.entries) { entry in
                            EntryView(entry: entry).id(entry.id)
                        }
                        if let pending = model.pending {
                            EntryView(entry: GameEntry(id: -1, kind: "player", text: pending, clock: model.clock))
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
            .safeAreaInset(edge: .bottom) { inputBar }
            .sheet(isPresented: $showsHero) { hero }
        }
        .task { await model.refresh() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { Task { await model.refresh() } }
        }
    }

    private var inputBar: some View {
        HStack(alignment: .bottom, spacing: 10) {
            TextField("Что ты делаешь?", text: $text, axis: .vertical)
                .lineLimit(1...5)
                .focused($isWriting)
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .background(.background, in: .rect(cornerRadius: 20))
                .submitLabel(.send)
                .onSubmit(send)
            Button(action: send) {
                Image(systemName: "arrow.up.circle.fill").font(.system(size: 34))
            }
            .disabled(model.isBusy || text.trimmingCharacters(in: .whitespaces).isEmpty)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .background(.bar)
    }

    private var hero: some View {
        NavigationStack {
            List {
                Section("Состояние") { Text(model.condition) }
                Section("При себе") {
                    ForEach(model.inventory, id: \.self) { Text($0) }
                }
            }
            .navigationTitle("Странник")
            .navigationBarTitleDisplayMode(.inline)
        }
        .presentationDetents([.medium])
    }

    private func send() {
        let move = text
        text = ""
        Task { await model.act(move) }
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
                Label("Пока тебя не было · \(entry.clock)", systemImage: "hourglass")
                    .font(.caption).foregroundStyle(.secondary)
                Text(entry.text).font(.system(.body, design: .serif))
            }
            .padding(12)
            .background(.thinMaterial, in: .rect(cornerRadius: 12))
        case "dream":
            VStack(alignment: .leading, spacing: 6) {
                Label("Дурной сон", systemImage: "moon.zzz").font(.caption).foregroundStyle(.secondary)
                Text(entry.text).font(.system(.body, design: .serif).italic()).foregroundStyle(.secondary)
            }
        default:
            Text(entry.text)
                .font(.system(.body, design: .serif))
                .lineSpacing(4)
                .textSelection(.enabled)
        }
    }
}

private extension Color {
    static let parchment = Color(light: Color(red: 0.97, green: 0.94, blue: 0.87), dark: Color(red: 0.11, green: 0.10, blue: 0.09))

    init(light: Color, dark: Color) {
        self.init(uiColor: UIColor { $0.userInterfaceStyle == .dark ? UIColor(dark) : UIColor(light) })
    }
}
