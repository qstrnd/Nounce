import SwiftUI

/// A word's place in a run.
struct RunStep {
    let position: Int
    let count: Int
    let next: () -> Void
}

/// Goes through random words one after another and shows the scores at the end.
struct RunView: View {
    @Environment(AppModel.self) private var model
    @State var phrases: [Phrase]
    let close: () -> Void
    @State private var index = 0
    /// Only words that were recorded in this run.
    @State private var results: [UUID: Int] = [:]
    @State private var recorded: Set<UUID> = []

    var body: some View {
        if index < phrases.count {
            PracticeView(phrase: phrases[index],
                         run: RunStep(position: index + 1, count: phrases.count) {
                             withAnimation(.smooth) { index += 1 }
                         })
                .onChange(of: model.recorder.isRecording) { _, isRecording in
                    if isRecording { recorded.insert(phrases[index].id) }
                }
                .onChange(of: model.scores) { _, scores in
                    for id in recorded { results[id] = scores[id] }
                }
        } else {
            summary
        }
    }

    private var summary: some View {
        ScrollView {
            VStack(spacing: 20) {
                VStack(spacing: 14) {
                    if results.isEmpty {
                        Image(systemName: "checkmark").font(.system(size: 44, weight: .bold)).foregroundStyle(.warm)
                    } else {
                        ScoreRing(score: results.values.reduce(0, +) / results.count, size: 150)
                    }
                    Text("All Done").font(.system(.largeTitle, design: .rounded, weight: .bold))
                    Text(results.isEmpty ? "No words recorded this time." : "Your average for \(results.count) of \(phrases.count) words")
                        .font(.subheadline).foregroundStyle(.secondary)
                }
                .padding(.vertical, 20)
                VStack(spacing: 14) {
                    ForEach(phrases) { phrase in
                        HStack {
                            Text(phrase.text).font(.headline)
                            Spacer()
                            if let score = results[phrase.id] {
                                Text(Verdict(score: score).title).font(.subheadline).foregroundStyle(.secondary)
                                Text("\(score)%").font(.headline).monospacedDigit()
                            } else {
                                Text("Skipped").font(.subheadline).foregroundStyle(.secondary)
                            }
                        }
                        .accessibilityElement(children: .combine)
                    }
                }
                .glassCard()
            }
            .padding(16)
        }
        .safeAreaBar(edge: .bottom) {
            HStack(spacing: 12) {
                WideButton(title: "New Words", isWarm: true) {
                    phrases = model.randomPhrases()
                    results = [:]
                    recorded = []
                    withAnimation(.smooth) { index = 0 }
                }
                WideButton(title: "Done", isWarm: false, action: close)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
        }
        .background { LitBackground(glows: LitBackground.app) }
        .navigationBarTitleDisplayMode(.inline)
    }
}

struct RunProgress: View {
    let run: RunStep

    var body: some View {
        VStack(spacing: 5) {
            Text("\(run.position) of \(run.count)").font(.subheadline.weight(.semibold)).monospacedDigit()
            Capsule().fill(.primary.opacity(0.1))
                .overlay(alignment: .leading) {
                    Capsule().fill(.warm).frame(width: 130 * CGFloat(run.position) / CGFloat(run.count))
                }
                .frame(width: 130, height: 5)
        }
        .accessibilityElement(children: .combine)
    }
}

struct NextButton: View {
    let run: RunStep
    /// Whether the word has been said.
    let isDone: Bool

    var body: some View {
        let isLast = run.position == run.count
        WideButton(title: isLast ? "Finish" : isDone ? "Next Word" : "Skip", isWarm: isDone, action: run.next)
            .frame(maxWidth: 220)
    }
}

struct WideButton: View {
    let title: String
    let isWarm: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.headline)
                .foregroundStyle(isWarm ? .white : .primary)
                .frame(maxWidth: .infinity, minHeight: 48)
                .contentShape(.capsule)
                .glassEffect(isWarm ? .regular.tint(.coral).interactive() : .regular.interactive(), in: .capsule)
        }
        .buttonStyle(.plain)
    }
}
