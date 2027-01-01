import AVFoundation
import CryptoKit
import SpeechCore
import SwiftUI

struct Phrase: Codable, Identifiable, Hashable {
    let id: UUID
    let text: String

    /// The same text always gets the same ID, so a recording is found again
    /// even if the phrase was not in the list when it was made.
    init(text: String) {
        self.text = text
        let hash = Array(SHA256.hash(data: Data(text.lowercased().utf8)))
        id = UUID(uuid: (hash[0], hash[1], hash[2], hash[3], hash[4], hash[5], hash[6], hash[7],
                         hash[8], hash[9], hash[10], hash[11], hash[12], hash[13], hash[14], hash[15]))
    }
}

struct WordPronunciation: Identifiable {
    let id: Int
    let word: String
    var collegiate: [Pronunciation] = []
    var learners: [Pronunciation] = []
}

@Observable
final class AppModel {
    private(set) var phrases: [Phrase]
    /// The phrase being practised.
    var phrase: Phrase?
    var voiceID: String { didSet { UserDefaults.standard.set(voiceID, forKey: "voice") } }
    private(set) var keys = Keys.load()

    private(set) var referenceURL: URL?
    private(set) var takeURL: URL?
    private(set) var referenceTrace: VoiceTrace?
    private(set) var comparison: Comparison?
    /// Estimates from 0 to 100, by phrase.
    private(set) var scores: [UUID: Int]
    private(set) var isScoring = false
    private(set) var words: [WordPronunciation] = []
    private(set) var isLoadingReference = false
    private(set) var isLoadingWords = false
    var error: String?
    private(set) var dictionaryError: String?

    let player = Player()
    let recorder = Recorder()

    private var referenceClip: AudioClip?
    private var userClip: AudioClip?
    private var scorer: (text: String, usesAmazon: Bool, value: PronunciationScorer)?
    private let folder = URL.applicationSupportDirectory.appending(path: "Nounce")
    private var dictionaryFolder: URL { folder.appending(path: "Dictionary") }

    /// Everything that decides which reference is shown.
    struct ReferenceID: Hashable { let phrase: Phrase?; let voice: String; let usesAmazon: Bool; let region: String; let keyID: String }
    struct DictionaryID: Hashable { let phrase: Phrase?; let collegiate: String; let learners: String }

    init() {
        let saved = UserDefaults.standard.data(forKey: "phrases")
            .flatMap { try? JSONDecoder().decode([Phrase].self, from: $0) }
        let phrases = saved ?? [Phrase(text: "cache")]
        self.phrases = phrases
        scores = UserDefaults.standard.data(forKey: "scores")
            .flatMap { try? JSONDecoder().decode([UUID: Int].self, from: $0) } ?? [:]
        voiceID = UserDefaults.standard.string(forKey: "voice") ?? "Ruth"
        // Recordings are filed by phrase ID, so the starter phrase must keep its ID too.
        if saved == nil { savePhrases() }
    }

    var voice: PollyVoice { PollyVoice.all.first { $0.id == voiceID } ?? PollyVoice.all[0] }
    var usesAmazon: Bool { keys.aws.isComplete }
    var referenceName: String { usesAmazon ? voice.id : "iPhone voice" }
    var hasDictionary: Bool { !keys.collegiate.isEmpty || !keys.learners.isEmpty }
    var referenceID: ReferenceID {
        ReferenceID(phrase: phrase, voice: voiceID, usesAmazon: usesAmazon,
                    region: keys.aws.region, keyID: keys.aws.accessKeyID)
    }
    var dictionaryID: DictionaryID {
        DictionaryID(phrase: phrase, collegiate: keys.collegiate, learners: keys.learners)
    }

    // MARK: Phrases

    /// Ready-made words that are not in the user's list yet.
    var suggestions: [String] {
        let own = Set(phrases.map { $0.text.lowercased() })
        return WordList.commonlyMisread.filter { !own.contains($0.lowercased()) }
    }

    /// Adds the text to the list, unless it is there already.
    func add(_ text: String) -> Phrase? {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }
        if let existing = phrases.first(where: { $0.text.caseInsensitiveCompare(text) == .orderedSame }) { return existing }
        let phrase = Phrase(text: text)
        keep(phrase)
        return phrase
    }

    /// A random mix of the user's own and ready-made words.
    func randomPhrases(_ count: Int = 10) -> [Phrase] {
        Array((phrases + suggestions.map { Phrase(text: $0) }).shuffled().prefix(count))
    }

    private func keep(_ phrase: Phrase) {
        guard !phrases.contains(where: { $0.id == phrase.id }) else { return }
        phrases.insert(phrase, at: 0)
        savePhrases()
    }

    func delete(_ phrase: Phrase) {
        phrases.removeAll { $0.id == phrase.id }
        try? FileManager.default.removeItem(at: takeFile(for: phrase))
        setScore(nil, for: phrase)
        savePhrases()
    }

    private func setScore(_ score: Int?, for phrase: Phrase) {
        scores[phrase.id] = score
        UserDefaults.standard.set(try? JSONEncoder().encode(scores), forKey: "scores")
    }

    private func savePhrases() {
        UserDefaults.standard.set(try? JSONEncoder().encode(phrases), forKey: "phrases")
    }

    func save(_ keys: Keys) throws {
        try keys.save()
        self.keys = keys
    }

    // MARK: Reference voice

    func loadReference() async {
        player.stop()
        recorder.stop()
        referenceURL = nil; referenceClip = nil; referenceTrace = nil
        takeURL = nil; userClip = nil; comparison = nil; error = nil; isScoring = false
        guard let phrase else { return }
        isLoadingReference = true
        defer { if !Task.isCancelled { isLoadingReference = false } }
        do {
            let url = try await referenceFile(for: phrase.text)
            let (clip, trace) = try await Self.analyse(url)
            guard !Task.isCancelled else { return }
            referenceURL = url; referenceClip = clip; referenceTrace = trace
            let take = takeFile(for: phrase)
            if FileManager.default.fileExists(atPath: take.path(percentEncoded: false)) { await compare(take) }
            isLoadingReference = false
            await prepareScorer(for: phrase)
        } catch {
            if !Task.isCancelled { self.error = error.localizedDescription }
        }
    }

    private func referenceFile(for text: String) async throws -> URL {
        if usesAmazon {
            return try await cached("polly-generative-\(voice.id)", text, type: "mp3") { [voice, keys] url in
                try await Polly.synthesize(text, voice: voice, credentials: keys.aws).write(to: url, options: .atomic)
            }
        }
        return try await systemFile(for: text, voice: SystemVoice.main(british: voice.accent == "British"))
    }

    private func systemFile(for text: String, voice: AVSpeechSynthesisVoice?) async throws -> URL {
        try await cached("ios-\(voice?.identifier ?? "default")", text, type: "wav") { url in
            try await SystemVoice.speak(text, voice: voice, to: url)
        }
    }

    /// Each phrase is generated once per voice and then read from disk.
    private func cached(_ source: String, _ text: String, type: String,
                        make: (URL) async throws -> Void) async throws -> URL {
        let name = SHA256.hash(data: Data("\(source)|\(text)".utf8)).map { String(format: "%02x", $0) }.joined()
        let directory = folder.appending(path: "Reference")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let url = directory.appending(path: "\(name).\(type)")
        if FileManager.default.fileExists(atPath: url.path(percentEncoded: false)) { return url }
        // Finished files only, in case this is interrupted.
        let draft = directory.appending(path: "\(UUID()).\(type)")
        defer { try? FileManager.default.removeItem(at: draft) }
        try await make(draft)
        if !FileManager.default.fileExists(atPath: url.path(percentEncoded: false)) {
            try FileManager.default.moveItem(at: draft, to: url)
        }
        return url
    }

    // MARK: Score

    /// Gets the phrase spoken by several voices, which the score compares with.
    private func prepareScorer(for phrase: Phrase) async {
        if scorer?.text != phrase.text || scorer?.usesAmazon != usesAmazon {
            scorer = nil
            isScoring = true
            var files: [URL] = []
            for voice in SystemVoice.varied {
                if let file = try? await systemFile(for: phrase.text, voice: voice) { files.append(file) }
                if Task.isCancelled { return }
            }
            let amazon = usesAmazon ? referenceClip : nil
            let value = await Self.makeScorer(files, adding: amazon)
            guard !Task.isCancelled else { return }
            scorer = value.map { (phrase.text, usesAmazon, $0) }
        }
        await updateScore()
    }

    private func updateScore() async {
        guard let phrase, let scorer, scorer.text == phrase.text, let userClip else {
            isScoring = false
            return
        }
        isScoring = true
        let score = await Self.score(userClip, with: scorer.value)
        guard self.phrase == phrase, !recorder.isRecording, takeURL != nil else { return }
        setScore(score, for: phrase)
        isScoring = false
    }

    @concurrent private nonisolated static func makeScorer(_ files: [URL], adding clip: AudioClip?) async -> PronunciationScorer? {
        let clips = files.compactMap { try? AudioClip(contentsOf: $0).trimmed() }
        return PronunciationScorer(references: clips + (clip.map { [$0] } ?? []))
    }

    @concurrent private nonisolated static func score(_ clip: AudioClip, with scorer: PronunciationScorer) async -> Int {
        scorer.score(clip)
    }

    @concurrent private nonisolated static func analyse(_ url: URL) async throws -> (AudioClip, VoiceTrace) {
        let clip = try AudioClip(contentsOf: url).trimmed()
        return (clip, VoiceTrace(clip))
    }

    @concurrent private nonisolated static func compare(_ url: URL, with reference: AudioClip) async throws -> (AudioClip, Comparison) {
        let clip = try AudioClip(contentsOf: url).trimmed()
        return (clip, Comparison(reference: reference, user: clip))
    }

    // MARK: Your voice

    private func takeFile(for phrase: Phrase) -> URL {
        folder.appending(path: "Takes/\(phrase.id).wav")
    }

    func hasTake(_ phrase: Phrase) -> Bool {
        let file = takeFile(for: phrase)
        // Reading takeURL keeps views up to date after a recording.
        return takeURL == file || FileManager.default.fileExists(atPath: file.path(percentEncoded: false))
    }

    func toggleRecording() async {
        guard let phrase else { return }
        if recorder.isRecording { return await finishRecording() }
        player.stop()
        error = nil
        do {
            try FileManager.default.createDirectory(at: folder.appending(path: "Takes"), withIntermediateDirectories: true)
            comparison = nil; takeURL = nil; userClip = nil
            setScore(nil, for: phrase)
            try await recorder.start(to: takeFile(for: phrase))
            // The phrase may have changed while macOS asked for microphone access.
            if self.phrase != phrase { recorder.stop() }
        } catch {
            self.error = error.localizedDescription
        }
    }

    func finishRecording() async {
        guard recorder.isRecording, let phrase else { return }
        recorder.stop()
        await compare(takeFile(for: phrase))
    }

    private func compare(_ url: URL) async {
        guard let referenceClip else { return }
        let id = referenceID
        do {
            let (clip, result) = try await Self.compare(url, with: referenceClip)
            guard id == referenceID, !recorder.isRecording else { return }
            userClip = clip
            comparison = result
            takeURL = url
            if let phrase { keep(phrase) }
            // While the voices are still being prepared, the score follows after that.
            if scorer != nil { await updateScore() }
        } catch {
            if id == referenceID { self.error = error.localizedDescription }
        }
    }

    /// Plays the reference without opening the phrase. Returns what is played.
    func listen(to phrase: Phrase) async -> URL? {
        error = nil
        do {
            let url = try await referenceFile(for: phrase.text)
            play([url])
            return url
        } catch {
            self.error = error.localizedDescription
            return nil
        }
    }

    func play(_ urls: [URL?], rate: Float = 1) {
        guard !recorder.isRecording else { return }
        do { try player.play(urls.compactMap { $0 }, rate: rate) } catch { self.error = error.localizedDescription }
    }

    // MARK: Dictionary

    func loadWords() async {
        words = []
        dictionaryError = nil
        isLoadingWords = false
        guard let phrase, hasDictionary else { return }
        isLoadingWords = true
        defer { if !Task.isCancelled { isLoadingWords = false } }
        var result: [WordPronunciation] = []
        do {
            for (index, word) in MerriamWebster.words(in: phrase.text).enumerated() {
                var entry = WordPronunciation(id: index, word: word)
                entry.collegiate = try await lookUp(word, in: .collegiate, key: keys.collegiate)
                entry.learners = try await lookUp(word, in: .learners, key: keys.learners)
                result.append(entry)
            }
            if !Task.isCancelled { words = result }
        } catch {
            if !Task.isCancelled { dictionaryError = error.localizedDescription }
        }
    }

    private func lookUp(_ word: String, in dictionary: MerriamWebster.Dictionary, key: String) async throws -> [Pronunciation] {
        guard !key.isEmpty else { return [] }
        return try await MerriamWebster.lookUp(word, in: dictionary, key: key, cache: dictionaryFolder)
    }
}
