import Foundation
import Testing
@testable import SpeechCore

/// A buzzy, voice-like tone gliding between two pitches.
private func glide(from start: Double, to end: Double, seconds: Double) -> [Float] {
    let count = Int(seconds * AudioClip.sampleRate)
    var phase = 0.0
    return (0..<count).map { i in
        phase += (start + (end - start) * Double(i) / Double(count)) / AudioClip.sampleRate
        return Float((1...6).reduce(0.0) { $0 + sin(2 * .pi * phase * Double($1)) / Double($1) } * 0.2)
    }
}

private func silence(_ seconds: Double) -> [Float] {
    [Float](repeating: 0, count: Int(seconds * AudioClip.sampleRate))
}

private func say(_ text: String, rate: Int = 175, voice: String = "Samantha") throws -> AudioClip {
    let url = FileManager.default.temporaryDirectory.appending(path: "\(UUID()).wav")
    defer { try? FileManager.default.removeItem(at: url) }
    let process = Process()
    process.executableURL = URL(filePath: "/usr/bin/say")
    process.arguments = ["-v", voice, "-r", "\(rate)", "-o", url.path(), "--data-format=LEI16@22050", text]
    try process.run()
    process.waitUntilExit()
    return try AudioClip(contentsOf: url).trimmed()
}

@Test(arguments: [80.0, 120, 220, 350])
func findsSteadyPitch(hz: Double) throws {
    let found = PitchTracker.track(AudioClip(samples: glide(from: hz, to: hz, seconds: 0.5)))
    let middle = found[10..<40].compactMap { $0 }
    #expect(middle.count == 30)
    #expect(middle.allSatisfy { abs($0 - hz) < hz * 0.02 })
}

@Test(arguments: ["cache", "The cache was cleared this morning", "schedule", "Are you sure about the queue?"])
func speechPitchIsContinuous(text: String) throws {
    let pitch = PitchTracker.track(try say(text))
    let voiced = pitch.compactMap { $0 }
    #expect(Double(voiced.count) > Double(pitch.count) * 0.2)
    for (a, b) in zip(pitch, pitch.dropFirst()) {
        if let a, let b { #expect(abs(12 * log2(a / b)) < 3) }
    }
    let sorted = voiced.sorted()
    // Samantha speaks at about 105 to 275 Hz, falling low at the end of a word.
    #expect((105...240).contains(sorted[sorted.count / 2]))
    print("PITCH", text, pitch.map { $0.map { String(Int($0)) } ?? "-" }.joined(separator: " "))
}

@Test func noiseHasNoPitch() {
    var generator = SystemRandomNumberGenerator()
    let noise = (0..<8000).map { _ in Float.random(in: -0.3...0.3, using: &generator) }
    #expect(PitchTracker.track(AudioClip(samples: noise)).allSatisfy { $0 == nil })
}

@Test func trimsSilenceAndClicks() throws {
    let click = [Float](repeating: 0.5, count: 80)
    let clip = AudioClip(samples: click + silence(0.5) + glide(from: 200, to: 150, seconds: 0.4) + silence(0.7))
    #expect(abs(try clip.trimmed().duration - 0.48) < 0.03)
    #expect(throws: SpeechError.tooQuiet) { try AudioClip(samples: silence(1)).trimmed() }
}

@Test func sameMelodyMatchesAcrossVoicesAndSpeeds() {
    let high = AudioClip(samples: glide(from: 240, to: 180, seconds: 0.5))
    let low = AudioClip(samples: glide(from: 120, to: 90, seconds: 0.5))
    let result = Comparison(reference: high, user: low)
    for (a, b) in zip(result.reference.pitch, result.user.pitch) {
        if let a, let b { #expect(abs(a - b) < 0.5) }
    }
}

@Test func alignsTheSamePhraseSpokenSlower() throws {
    let normal = try say("The cache was cleared this morning", rate: 240)
    let slow = try say("The cache was cleared this morning", rate: 100)
    #expect(slow.duration > normal.duration * 1.15)
    let result = Comparison(reference: normal, user: slow)
    #expect(result.alignedPitch.count == result.reference.pitch.count)

    func error(_ other: [Double]) -> Double {
        zip(result.reference.loudness, other).reduce(0) { $0 + abs($1.0 - $1.1) }
    }
    #expect(error(result.alignedLoudness) < error(result.user.loudness) * 0.7)
}

@Test func signsLikeTheAWSTestSuite() {
    var request = URLRequest(url: URL(string: "https://example.amazonaws.com/")!)
    request.httpMethod = "GET"
    AWSSigner.sign(&request,
                   credentials: AWSCredentials(accessKeyID: "AKIDEXAMPLE",
                                               secretAccessKey: "wJalrXUtnFEMI/K7MDENG+bPxRfiCYEXAMPLEKEY"),
                   service: "service", date: Date(timeIntervalSince1970: 1_440_938_160))
    #expect(request.value(forHTTPHeaderField: "Authorization")?.hasSuffix(
        "Signature=5fa00fa31553b73ebf1942676e86291e8372ff2a2260956d9b8aae1d763fbf31") == true)
}

@Test func readsDictionaryEntries() throws {
    let json = Data("""
    [{"meta":{"id":"cache:1","stems":["cache","caches"]},"fl":"noun",
      "hwi":{"hw":"cache","prs":[{"mw":"ˈkash","sound":{"audio":"cache001"}}]}},
     {"meta":{"id":"cachet","stems":["cachet"]},"fl":"noun",
      "hwi":{"hw":"ca*chet","prs":[{"mw":"ka-ˈshā"}]}}]
    """.utf8)
    let exact = try MerriamWebster.parse(json, word: "Cache")
    #expect(exact.map(\.text) == ["ˈkash"])
    #expect(try MerriamWebster.parse(json, word: "caches").map(\.headword) == ["cache"])
    #expect(try MerriamWebster.parse(json, word: "cachet").map(\.headword) == ["ca·chet"])
    #expect(try MerriamWebster.parse(Data(#"["cash","cachet"]"#.utf8), word: "cachhe").isEmpty)
    #expect(throws: SpeechError.self) { try MerriamWebster.parse(Data("Invalid API key.".utf8), word: "cache") }
}

@Test func splitsPhrasesIntoWords() {
    #expect(MerriamWebster.words(in: "Don’t clear the “cache”, well-known!") == ["Don't", "clear", "the", "cache", "well-known"])
}

@Test func dictionaryAnswersAreReadFromDisk() async throws {
    let cache = FileManager.default.temporaryDirectory.appending(path: "\(UUID())")
    try FileManager.default.createDirectory(at: cache, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: cache) }
    let entry = #"[{"meta":{"stems":["debt"]},"hwi":{"hw":"debt","prs":[{"mw":"ˈdet"}]}}]"#
    try Data(entry.utf8).write(to: cache.appending(path: "collegiate-debt.json"))

    // The key is not valid, so these can only come from the saved file.
    let found = try await MerriamWebster.lookUp("Debt", in: .collegiate, key: "invalid", cache: cache)
    #expect(found.map(\.text) == ["ˈdet"])

    // A rejected key must not be saved as an answer.
    await #expect(throws: (any Error).self) {
        try await MerriamWebster.lookUp("cache", in: .collegiate, key: "invalid", cache: cache)
    }
    #expect(try FileManager.default.contentsOfDirectory(atPath: cache.path()).count == 1)
}

@Test func scoreTellsRightFromWrong() throws {
    let scorer = try #require(PronunciationScorer(references: ["Samantha", "Daniel", "Karen", "Moira", "Tessa"].map {
        try say("island", voice: $0)
    }))
    let right = scorer.score(try say("island", voice: "Rishi"))
    let misread = scorer.score(try say("iz land", voice: "Rishi"))
    let other = scorer.score(try say("receipt", voice: "Rishi"))
    #expect(right >= 75)
    #expect(misread < right - 15)
    #expect(other < 40)
}

@Test func scoreNeedsSeveralVoices() {
    let clip = AudioClip(samples: glide(from: 200, to: 150, seconds: 0.4))
    #expect(PronunciationScorer(references: [clip, clip]) == nil)
}
