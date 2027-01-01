import SwiftUI

/// The user's words as cards, and ready-made words to pick from.
struct HomeView: View {
    @Environment(AppModel.self) private var model
    @State private var draft = ""
    @State private var showSettings = false
    @State private var path: [Route] = []

    enum Route: Hashable {
        case phrase(Phrase)
        case run([Phrase])
    }
    @FocusState private var isTyping: Bool

    var body: some View {
        NavigationStack(path: $path) {
            ScrollView {
                VStack(spacing: 14) {
                    if let error = model.error { ErrorBanner(message: error) }
                    ForEach(model.phrases) { PhraseCard(phrase: $0) }
                    if !model.suggestions.isEmpty { suggestionCard.padding(.top, 8) }
                }
                .padding(16)
                .animation(.smooth(duration: 0.35), value: model.phrases)
            }
            .scrollDismissesKeyboard(.interactively)
            .safeAreaBar(edge: .bottom) { addBar }
            .background { LitBackground(glows: LitBackground.app) }
            .navigationTitle("Practice") // not shown, but named by the back button
            .navigationBarTitleDisplayMode(.inline)
            .toolbar(removing: .title)
            .toolbar { Button("Settings", systemImage: "gearshape") { showSettings = true } }
            .navigationDestination(for: Route.self) { route in
                switch route {
                case .phrase(let phrase): PracticeView(phrase: phrase)
                case .run(let phrases): RunView(phrases: phrases) { path = [] }
                }
            }
            .sheet(isPresented: $showSettings) { SettingsView() }
        }
    }

    private var suggestionCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            SectionTitle("Commonly misread words")
            FlowLayout {
                ForEach(model.suggestions, id: \.self) { word in
                    Button { open(word) } label: {
                        Text(word)
                            .font(.subheadline.weight(.medium))
                            .padding(.horizontal, 14)
                            .frame(minHeight: 38)
                            .cardControl()
                            .contentShape(.capsule)
                    }
                    .buttonStyle(PressedScale())
                }
            }
        }
        .glassCard()
    }

    private var addBar: some View {
        HStack(spacing: 10) {
            TextField("Add a word or sentence", text: $draft)
                .focused($isTyping)
                .submitLabel(.done)
                .onSubmit(add)
                .padding(.horizontal, 20)
                .frame(height: 54)
                .contentShape(.capsule)
                .onTapGesture { isTyping = true }
                .glassEffect(.regular.interactive(), in: .capsule)
            // Adds what is typed. With nothing typed it starts a run through random words.
            Button { if isDraftEmpty { startRun() } else { add() } } label: {
                Image(systemName: isDraftEmpty ? "play.fill" : "arrow.up")
                    .font(.system(size: 20, weight: .bold))
                    .contentTransition(.symbolEffect(.replace))
                    .foregroundStyle(.white)
                    .frame(width: 54, height: 54)
                    .background(.warm, in: .circle)
                    .overlay { Circle().strokeBorder(.white.opacity(0.35), lineWidth: 1.5) }
                    .shadow(color: .coral.opacity(0.4), radius: 10, y: 3)
            }
            .buttonStyle(PressedScale())
            .accessibilityLabel(isDraftEmpty ? "Practice random words" : "Add")
        }
        .animation(.snappy, value: isDraftEmpty)
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
    }

    private var isDraftEmpty: Bool { draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    private func startRun() {
        isTyping = false
        path = [.run(model.randomPhrases())]
    }

    private func add() {
        open(draft)
        draft = ""
    }

    /// Ready-made words move to the user's own cards once opened.
    private func open(_ text: String) {
        guard let phrase = model.add(text) else { return }
        isTyping = false
        path = [.phrase(phrase)]
    }
}

private struct PhraseCard: View {
    @Environment(AppModel.self) private var model
    let phrase: Phrase
    @State private var audio: URL?
    @State private var isLoading = false

    private var status: String {
        guard model.hasTake(phrase) else { return "Not recorded yet" }
        return model.scores[phrase.id].map { "\($0)% · \(Verdict(score: $0).title)" } ?? "Recorded"
    }

    private var isPlaying: Bool { audio != nil && model.player.current == audio }

    var body: some View {
        HStack(spacing: 16) {
            Button(action: listen) {
                Image(systemName: isPlaying ? "stop.fill" : "speaker.wave.2.fill")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(isPlaying ? .white : Color.referenceVoice)
                    .contentTransition(.symbolEffect(.replace))
                    .opacity(isLoading ? 0 : 1)
                    .overlay { if isLoading { ProgressView() } }
                    .frame(width: 52, height: 52)
                    .background { Circle().fill(Color.referenceVoice).opacity(isPlaying ? 1 : 0) }
                    .background(Color(.tertiarySystemBackground), in: .circle)
                    .shadow(color: .black.opacity(0.1), radius: 8, y: 2)
            }
            .buttonStyle(PressedScale())
            .accessibilityLabel(isPlaying ? "Stop" : "Listen to \(phrase.text)")

            NavigationLink(value: HomeView.Route.phrase(phrase)) {
                HStack {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(phrase.text)
                            .font(phrase.text.count > 24 ? .headline : .title2.bold())
                            .lineLimit(2)
                            .multilineTextAlignment(.leading)
                        HStack(spacing: 6) {
                            if model.hasTake(phrase) { Circle().fill(Color.userVoice).frame(width: 7, height: 7) }
                            Text(status)
                        }
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.right").font(.body.weight(.semibold)).foregroundStyle(.secondary)
                }
                .contentShape(.rect)
            }
            .buttonStyle(PressedScale())
            .accessibilityLabel(phrase.text)
        }
        .glassCard()
        .contentShape(.contextMenuPreview, .rect(cornerRadius: 32))
        .contextMenu {
            Button("Delete", systemImage: "trash", role: .destructive) { model.delete(phrase) }
        }
        .accessibilityAction(named: "Delete") { model.delete(phrase) }
    }

    private func listen() {
        if isPlaying { return model.player.stop() }
        isLoading = true
        Task {
            audio = await model.listen(to: phrase)
            isLoading = false
        }
    }
}
