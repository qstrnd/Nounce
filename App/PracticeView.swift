import SpeechCore
import SwiftUI

/// Hear a phrase, say it, and see both voices together.
struct PracticeView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.scenePhase) private var scenePhase
    let phrase: Phrase
    /// Set while this is one of several words in a run.
    var run: RunStep?
    @AppStorage("slow") private var slow = false
    @State private var showSettings = false
    /// Microphone level while recording, from 0 to 1.
    @State private var level = 0.0

    private var isRecording: Bool { model.recorder.isRecording }

    var body: some View {
        ScrollView {
            VStack(spacing: 20) {
                hero
                if let error = model.error { ErrorBanner(message: error) }
                if model.comparison != nil, model.isScoring || model.scores[phrase.id] != nil {
                    ScoreCard(score: model.isScoring ? nil : model.scores[phrase.id])
                }
                if let trace = model.referenceTrace {
                    ComparisonView(reference: trace, comparison: model.comparison, referenceName: model.referenceName)
                } else if model.isLoadingReference {
                    ProgressView("Preparing the reference voice…").frame(maxWidth: .infinity, minHeight: 260)
                }
                if !model.usesAmazon {
                    Button { showSettings = true } label: {
                        Text("Using the iPhone's voice. \(Text("Add Amazon keys").bold())")
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                    .buttonStyle(PressedScale())
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity)
        }
        .id(phrase.id) // starts at the top for every word of a run
        .safeAreaBar(edge: .bottom) { controls }
        .background {
            LitBackground(glows: glows)
                .animation(isRecording ? .linear(duration: 0.1) : .easeInOut(duration: 0.5), value: glows)
        }
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $showSettings) { SettingsView() }
        .sensoryFeedback(.impact, trigger: isRecording)
        .toolbar { if let run { ToolbarItem(placement: .principal) { RunProgress(run: run) } } }
        .onChange(of: phrase, initial: true) { model.phrase = phrase }
        .onChange(of: model.referenceURL) { _, url in
            if run != nil, url != nil { model.play([url], rate: slow ? 0.6 : 1) }
        }
        .onDisappear { model.player.stop(); model.recorder.stop() }
        .onChange(of: scenePhase) {
            if scenePhase == .background { Task { await model.finishRecording() } }
        }
        .task(id: model.referenceID) { await model.loadReference() }
        .task(id: model.dictionaryID) { await model.loadWords() }
        .task(id: isRecording) { await followRecording() }
    }

    /// Blue is the reference voice, warm is the user's. Whoever is heard shines brighter.
    private var glows: [LitBackground.Glow] {
        let current = model.player.current
        let reference = current == nil ? 0.55 : current == model.referenceURL ? 1 : 0.25
        let user = isRecording ? 0.35 + 0.65 * level
            : current != nil && current == model.takeURL ? 1 : model.takeURL == nil ? 0.15 : 0.5
        return [
            .init(color: .referenceVoice, source: UnitPoint(x: 0.05, y: 0.1), strength: isRecording ? 0.15 : reference),
            .init(color: .amber, source: UnitPoint(x: 1, y: 0.55), strength: user),
            .init(color: .raspberry, source: UnitPoint(x: 0.4, y: 1.05), strength: user),
        ]
    }

    private func followRecording() async {
        while isRecording, !Task.isCancelled {
            level = model.recorder.level()
            if model.recorder.elapsed >= Recorder.maximumSeconds { await model.finishRecording() }
            try? await Task.sleep(for: .milliseconds(60))
        }
        level = 0
    }

    // MARK: - Word

    private var hero: some View {
        VStack(spacing: 10) {
            Text(phrase.text)
                .font(.system(size: phrase.text.count > 24 ? 28 : 48, weight: .bold, design: .rounded))
                .minimumScaleFactor(0.5)
                .multilineTextAlignment(.center)
                .textSelection(.enabled)
            DictionaryView(showSettings: $showSettings)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 8)
    }

    // MARK: - Controls

    private var controls: some View {
        VStack(spacing: 14) {
            if let run, !isRecording { NextButton(run: run, isDone: model.comparison != nil) }
            buttons
        }
        .animation(.snappy, value: isRecording)
        .animation(.snappy, value: model.comparison != nil)
    }

    private var buttons: some View {
        GlassEffectContainer(spacing: 8) {
            HStack(alignment: .center, spacing: 0) {
                playButton("Listen", "speaker.wave.2.fill", [model.referenceURL], tint: .referenceVoice,
                           isActive: isPlaying(model.referenceURL))
                playButton("You", "person.wave.2.fill", [model.takeURL], tint: .userVoice,
                           isActive: isPlaying(model.takeURL))
                RecordButton(isRecording: isRecording, level: level) { Task { await model.toggleRecording() } }
                    .disabled(model.referenceURL == nil)
                    .frame(maxWidth: .infinity)
                playButton("Both", "arrow.left.arrow.right", [model.referenceURL, model.takeURL], tint: .primary,
                           isActive: false)
                roundButton("Slow", "tortoise.fill", tint: .primary, isActive: slow) { slow.toggle() }
                    .accessibilityAddTraits(slow ? [.isToggle, .isSelected] : .isToggle)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
    }

    private func isPlaying(_ url: URL?) -> Bool { url != nil && model.player.current == url }

    private func playButton(_ title: String, _ symbol: String, _ urls: [URL?], tint: Color, isActive: Bool) -> some View {
        roundButton(title, isActive ? "stop.fill" : symbol, tint: tint, isActive: isActive) {
            if isActive { model.player.stop() } else { model.play(urls, rate: slow ? 0.6 : 1) }
        }
        .disabled(urls.contains(nil) || isRecording)
    }

    private func roundButton(_ title: String, _ symbol: String, tint: Color, isActive: Bool,
                             action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 5) {
                RoundIcon(symbol: symbol, tint: tint, isActive: isActive)
                Text(title).font(.caption2.weight(.medium))
            }
            .frame(maxWidth: .infinity)
            .contentShape(.rect)
        }
        .buttonStyle(FadesWhenDisabled())
        .animation(.easeInOut(duration: 0.2), value: isActive)
    }
}

private struct RoundIcon: View {
    let symbol: String
    let tint: Color
    let isActive: Bool

    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: 18, weight: .semibold))
            .contentTransition(.symbolEffect(.replace))
            .foregroundStyle(isActive ? Color(tint == .primary ? .systemBackground : .white) : tint)
            .frame(width: 52, height: 52)
            .contentShape(.circle)
            .glassEffect(isActive ? .regular.tint(tint).interactive() : .regular.interactive(), in: .circle)
    }
}

private struct FadesWhenDisabled: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label.opacity(isEnabled ? 1 : 0.4)
    }
}

/// A warm orb whose ring grows with the voice. While recording it becomes a stop button.
private struct RecordButton: View {
    let isRecording: Bool
    let level: Double
    let action: () -> Void
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        Button(action: action) {
            Image(systemName: isRecording ? "stop.fill" : "mic.fill")
                .font(.system(size: 28, weight: .semibold))
                .contentTransition(.symbolEffect(.replace))
                .foregroundStyle(.white)
                .frame(width: 78, height: 78)
                .background(.warm, in: .circle)
                .overlay { Circle().strokeBorder(.white.opacity(0.35), lineWidth: 1.5) }
                .shadow(color: .coral.opacity(0.45), radius: 12, y: 4)
                .background {
                    Circle().fill(.warm).opacity(isRecording ? 0.35 : 0)
                        .scaleEffect(1 + 0.55 * level)
                        .animation(.linear(duration: 0.1), value: level)
                }
        }
        .buttonStyle(PressedScale())
        .opacity(isEnabled ? 1 : 0.4)
        .accessibilityLabel(isRecording ? "Stop" : "Record")
    }
}

/// How Merriam-Webster writes the pronunciation.
struct DictionaryView: View {
    @Environment(AppModel.self) private var model
    @Binding var showSettings: Bool

    var body: some View {
        if !model.hasDictionary {
            Button { showSettings = true } label: {
                Label("Add pronunciation symbols", systemImage: "character.phonetic")
                    .font(.subheadline.weight(.semibold))
                    .padding(.horizontal, 16)
                    .frame(minHeight: 38)
                    .contentShape(.capsule)
                    .glassEffect(.regular.interactive(), in: .capsule)
            }
            .buttonStyle(.plain)
        } else if let error = model.dictionaryError {
            Text(error).font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.center)
        } else if model.isLoadingWords {
            ProgressView().controlSize(.small)
        } else if !model.words.isEmpty {
            VStack(spacing: 8) {
                if model.words.count == 1 { single(model.words[0]) } else { sentence }
                Image(.merriamWebster).resizable().frame(width: 50, height: 50)
                    .accessibilityLabel("Merriam-Webster")
            }
        }
    }

    /// Every pronunciation, since one word can have several ("record" as noun and verb).
    @ViewBuilder private func single(_ word: WordPronunciation) -> some View {
        if word.collegiate.isEmpty && word.learners.isEmpty {
            Text("Not in the dictionary").font(.subheadline).foregroundStyle(.secondary)
        }
        rows(word.collegiate) { "\\ \($0) \\" }
        rows(word.learners) { "/\($0)/" }
    }

    @ViewBuilder private func rows(_ items: [Pronunciation], symbols: @escaping (String) -> String) -> some View {
        ForEach(items, id: \.self) { item in
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(symbols(item.text)).font(.title2).textSelection(.enabled)
                // Says which is which when a word has several, such as "record".
                if items.count > 1, let kind = item.partOfSpeech {
                    Text(kind).font(.subheadline).foregroundStyle(.secondary)
                }
            }
        }
    }

    /// The first pronunciation of each word, under the word.
    private var sentence: some View {
        FlowLayout(spacing: 14, isCentered: true) {
            ForEach(model.words) { word in
                VStack(spacing: 2) {
                    Text(word.word).font(.caption).foregroundStyle(.secondary)
                    if let item = word.collegiate.first { Text(item.text) }
                    if let item = word.learners.first { Text("/\(item.text)/") }
                    if word.collegiate.isEmpty && word.learners.isEmpty { Text("–") }
                }
            }
        }
    }
}
