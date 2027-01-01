import AVFoundation
import SpeechCore

/// Plays one file, or several in a row.
@Observable
final class Player: NSObject, AVAudioPlayerDelegate {
    /// The file being played.
    private(set) var current: URL?
    @ObservationIgnored private var player: AVAudioPlayer?
    @ObservationIgnored private var queue: [URL] = []
    @ObservationIgnored private var rate: Float = 1

    func play(_ urls: [URL], rate: Float = 1) throws {
        stop()
        // Plays even when the ring/silent switch is set to silent, and together with music from other apps.
        try AVAudioSession.sharedInstance().setCategory(.playback, mode: .spokenAudio, options: .mixWithOthers)
        try AVAudioSession.sharedInstance().setActive(true)
        queue = urls
        self.rate = rate
        try playNext()
    }

    func stop() {
        player?.stop()
        player = nil
        queue = []
        current = nil
    }

    private func playNext() throws {
        guard !queue.isEmpty else { return stop() }
        let url = queue.removeFirst()
        let next = try AVAudioPlayer(contentsOf: url)
        next.delegate = self
        next.enableRate = true
        next.rate = rate
        player = next
        current = next.play() ? url : nil
    }

    nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        let finished = ObjectIdentifier(player)
        Task { @MainActor in
            // Ignore a player that has been replaced in the meantime.
            guard let current = self.player, ObjectIdentifier(current) == finished else { return }
            do { try self.playNext() } catch { self.stop() }
        }
    }
}

/// Records the microphone to a WAV file.
@Observable
final class Recorder {
    static let maximumSeconds = 30.0
    private(set) var isRecording = false
    @ObservationIgnored private var recorder: AVAudioRecorder?

    func start(to url: URL) async throws {
        guard await AVAudioApplication.requestRecordPermission() else {
            throw SpeechError.service("Microphone access is off. Turn it on in Settings › Apps › Nounce.")
        }
        // Measurement mode turns off voice processing that would change the recording.
        // Music from other apps gets quieter. With wireless headphones the iPhone's own microphone records:
        // theirs would switch the headphones to call quality, which interrupts the music.
        try AVAudioSession.sharedInstance().setCategory(.playAndRecord, mode: .measurement,
                                                        options: [.defaultToSpeaker, .allowBluetoothA2DP, .duckOthers])
        try AVAudioSession.sharedInstance().setActive(true)
        // Also brings the music back if recording fails to start.
        defer { if !isRecording { endSession() } }
        let recorder = try AVAudioRecorder(url: url, settings: [
            AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: 44_100,
            AVNumberOfChannelsKey: 1, AVLinearPCMBitDepthKey: 16,
        ])
        recorder.isMeteringEnabled = true
        guard recorder.record() else {
            throw SpeechError.service("Recording could not start. Check that a microphone is connected.")
        }
        self.recorder = recorder
        isRecording = true
    }

    var elapsed: Double { recorder?.currentTime ?? 0 }

    /// Input level from 0 to 1.
    func level() -> Double {
        recorder?.updateMeters()
        return max(0, min(1, (Double(recorder?.averagePower(forChannel: 0) ?? -60) + 50) / 50))
    }

    func stop() {
        guard let recorder else { return }
        recorder.stop()
        self.recorder = nil
        isRecording = false
        endSession()
    }

    /// Brings music from other apps back to its volume.
    private func endSession() {
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }
}

/// The voice built into iOS, used until Amazon keys are entered.
enum SystemVoice {
    static func main(british: Bool) -> AVSpeechSynthesisVoice? {
        AVSpeechSynthesisVoice(language: british ? "en-GB" : "en-US")
    }

    /// Up to five natural English voices, from different countries where possible.
    /// The score compares with all of them.
    static let varied: [AVSpeechSynthesisVoice] = {
        let natural = AVSpeechSynthesisVoice.speechVoices().filter {
            $0.language.hasPrefix("en") && !$0.voiceTraits.contains(.isNoveltyVoice)
                && !$0.voiceTraits.contains(.isPersonalVoice) && !$0.identifier.contains("eloquence")
                && !$0.identifier.contains("speech.synthesis.voice") // old, robotic voices
        }
        let order = ["en-US", "en-GB", "en-AU", "en-IE", "en-ZA"]
        let firsts = order.compactMap { language in natural.first { $0.language == language } }
        let rest = natural.filter { voice in !firsts.contains { $0.name == voice.name } }
        return Array((firsts + rest).prefix(5))
    }()

    static func speak(_ text: String, voice: AVSpeechSynthesisVoice?, to url: URL) async throws {
        let utterance = AVSpeechUtterance(string: text)
        utterance.voice = voice
        let synthesizer = AVSpeechSynthesizer()
        let writer = SpeechFileWriter(url: url)
        try await withCheckedThrowingContinuation { done in
            writer.done = done
            // Sendable, because the synthesizer may call this on any thread.
            synthesizer.write(utterance) { @Sendable buffer in writer.receive(buffer) }
        }
        // Released only now: the synthesizer stops if nothing holds on to it.
        withExtendedLifetime(synthesizer) {}
    }
}

/// Collects synthesized audio into a file. The synthesizer calls it from one thread at a time.
nonisolated private final class SpeechFileWriter: @unchecked Sendable {
    private let url: URL
    private var file: AVAudioFile?
    var done: CheckedContinuation<Void, Error>?

    init(url: URL) { self.url = url }

    func receive(_ buffer: AVAudioBuffer) {
        guard done != nil else { return }
        guard let buffer = buffer as? AVAudioPCMBuffer, buffer.frameLength > 0 else {
            // An empty buffer marks the end.
            return finish(file == nil ? .failure(SpeechError.unreadableAudio) : .success(()))
        }
        do {
            if file == nil {
                file = try AVAudioFile(forWriting: url, settings: buffer.format.settings,
                                       commonFormat: buffer.format.commonFormat,
                                       interleaved: buffer.format.isInterleaved)
            }
            try file?.write(from: buffer)
        } catch { finish(.failure(error)) }
    }

    private func finish(_ result: Result<Void, Error>) {
        file = nil
        done?.resume(with: result)
        done = nil
    }
}
