import SpeechCore
import SwiftUI

struct SettingsView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var keys = Keys()
    @State private var error: String?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    if let error { ErrorBanner(message: error) }
                    voices
                    amazon
                    dictionary
                    Text("Keys are stored in this iPhone's keychain.").font(.footnote).foregroundStyle(.secondary)
                }
                .padding(16)
            }
            .scrollDismissesKeyboard(.interactively)
            .background { LitBackground(glows: LitBackground.app) }
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel", systemImage: "xmark") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Save", systemImage: "checkmark", action: save) }
            }
        }
        .onAppear { keys = model.keys }
    }

    private var voices: some View {
        VStack(alignment: .leading, spacing: 14) {
            SectionTitle("Voice")
            ScrollView(.horizontal) {
                HStack(spacing: 6) { ForEach(PollyVoice.all) { VoiceBubble(voice: $0) } }
            }
            .scrollIndicators(.hidden)
            .contentMargins(.horizontal, 12, for: .scrollContent)
            .padding(.horizontal, -18) // scrolls up to the card's edges
            if !model.usesAmazon {
                Text("Without an Amazon key you hear the iPhone's own voice in the accent you pick.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
        }
        .glassCard()
        .clipShape(.rect(cornerRadius: 32))
    }

    private var amazon: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionTitle("Amazon Polly")
            TextField("Access key ID", text: $keys.aws.accessKeyID).keyField()
            SecureField("Secret access key", text: $keys.aws.secretAccessKey)
                // Stops iOS from offering to invent a password here.
                .textContentType(.oneTimeCode)
                .keyField()
            HStack {
                Text("Region").foregroundStyle(.secondary)
                TextField("Region", text: $keys.aws.region).multilineTextAlignment(.trailing)
            }
            .keyField()
            Text("The key needs only the polly:SynthesizeSpeech permission.").font(.footnote).foregroundStyle(.secondary)
        }
        .glassCard()
    }

    private var dictionary: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                SectionTitle("Merriam-Webster")
                Spacer()
                Image(.merriamWebster).resizable().frame(width: 50, height: 50).accessibilityHidden(true)
            }
            TextField("Learner's key", text: $keys.learners).keyField()
            TextField("Collegiate key", text: $keys.collegiate).keyField()
            Text(verbatim: "Learner's writes /ˈkæʃ/, Collegiate writes \\ ˈkash \\. One is enough.")
                .font(.footnote).foregroundStyle(.secondary)
            Link(destination: URL(string: "https://dictionaryapi.com/register/index")!) {
                Label("Get Free Keys", systemImage: "arrow.up.right")
                    .font(.subheadline.weight(.semibold))
                    .frame(maxWidth: .infinity, minHeight: 46)
                    .cardControl()
            }
            .buttonStyle(PressedScale())
        }
        .glassCard()
    }

    private func save() {
        func clean(_ s: String) -> String { s.trimmingCharacters(in: .whitespacesAndNewlines) }
        keys.aws = AWSCredentials(accessKeyID: clean(keys.aws.accessKeyID),
                                  secretAccessKey: clean(keys.aws.secretAccessKey), region: clean(keys.aws.region))
        keys.collegiate = clean(keys.collegiate)
        keys.learners = clean(keys.learners)
        do {
            if keys != model.keys { try model.save(keys) }
            dismiss()
        } catch {
            self.error = error.localizedDescription
        }
    }
}

/// A voice as a round swatch with its name below, and a ring around the chosen one.
private struct VoiceBubble: View {
    @Environment(AppModel.self) private var model
    let voice: PollyVoice

    var body: some View {
        let isChosen = model.voiceID == voice.id
        Button { model.voiceID = voice.id } label: {
            VStack(spacing: 6) {
                Text(voice.id.prefix(1))
                    .font(.title3.bold())
                    .foregroundStyle(.white)
                    .frame(width: 48, height: 48)
                    .background(voice.accent == "British" ? AnyShapeStyle(Color.referenceVoice.gradient) : AnyShapeStyle(.warm),
                                in: .circle)
                    .padding(5)
                    .overlay { Circle().strokeBorder(.primary, lineWidth: 2.5).opacity(isChosen ? 1 : 0) }
                Text(voice.id).font(.caption).fontWeight(isChosen ? .semibold : .regular)
                Text(voice.accent).font(.caption2).foregroundStyle(.secondary)
            }
            .lineLimit(1)
            .frame(width: 74)
            .contentShape(.rect)
        }
        .buttonStyle(PressedScale())
        .animation(.easeInOut(duration: 0.25), value: isChosen)
        .sensoryFeedback(.selection, trigger: isChosen)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(voice.id), \(voice.accent)")
        .accessibilityAddTraits(isChosen ? [.isButton, .isSelected] : .isButton)
    }
}

private extension View {
    func keyField() -> some View {
        autocorrectionDisabled()
            .textInputAutocapitalization(.never)
            .padding(.horizontal, 16)
            .frame(minHeight: 46)
            .cardControl()
    }
}
