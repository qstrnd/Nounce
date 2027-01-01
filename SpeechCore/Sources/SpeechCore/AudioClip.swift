import AVFoundation

/// Mono speech at a fixed 16 kHz, the format every analysis step works on.
public struct AudioClip: Sendable {
    public static let sampleRate = 16_000.0
    /// 10 ms per analysis frame.
    public static let hop = 160
    public static let frameDuration = Double(hop) / sampleRate

    public var samples: [Float]
    public var duration: Double { Double(samples.count) / Self.sampleRate }

    public init(samples: [Float]) { self.samples = samples }

    public init(contentsOf url: URL) throws {
        let file = try AVAudioFile(forReading: url)
        guard file.length > 0,
              let input = AVAudioPCMBuffer(pcmFormat: file.processingFormat,
                                           frameCapacity: AVAudioFrameCount(file.length)),
              let format = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: Self.sampleRate,
                                         channels: 1, interleaved: false),
              let converter = AVAudioConverter(from: file.processingFormat, to: format)
        else { throw SpeechError.unreadableAudio }
        try file.read(into: input)

        let ratio = Self.sampleRate / file.processingFormat.sampleRate
        let capacity = AVAudioFrameCount(Double(input.frameLength) * ratio) + 4096
        guard let output = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: capacity)
        else { throw SpeechError.unreadableAudio }

        // The converter calls this block synchronously, on this thread.
        nonisolated(unsafe) var pending: AVAudioPCMBuffer? = input
        var failure: NSError?
        converter.convert(to: output, error: &failure) { _, status in
            defer { pending = nil }
            status.pointee = pending == nil ? .endOfStream : .haveData
            return pending
        }
        if let failure { throw failure }
        guard let data = output.floatChannelData else { throw SpeechError.unreadableAudio }
        samples = Array(UnsafeBufferPointer(start: data[0], count: Int(output.frameLength)))
    }

    /// Loudness (RMS) of each 10 ms frame.
    public var envelope: [Float] {
        stride(from: 0, to: samples.count, by: Self.hop).map { start in
            let frame = samples[start..<min(start + Self.hop, samples.count)]
            return (frame.reduce(0) { $0 + $1 * $1 } / Float(frame.count)).squareRoot()
        }
    }

    /// Removes silence before and after the speech. Throws when there is no audible speech.
    public func trimmed() throws -> AudioClip {
        let levels = envelope
        guard let peak = levels.max(), peak > 0.003 else { throw SpeechError.tooQuiet }
        let noise = levels.sorted()[levels.count / 10]
        let threshold = min(max(peak * 0.03, noise * 2.5), peak * 0.15)

        // Runs under 30 ms are clicks (a key press, a mouse button), not speech.
        var runs: [Range<Int>] = []
        var start: Int?
        for i in 0...levels.count {
            if i < levels.count, levels[i] > threshold {
                start = start ?? i
            } else if let s = start {
                if i - s >= 3 { runs.append(s..<i) }
                start = nil
            }
        }
        guard let first = runs.first, let last = runs.last else { throw SpeechError.tooQuiet }
        let padding = 4
        let from = max(0, first.lowerBound - padding) * Self.hop
        let to = min(samples.count, (last.upperBound + padding) * Self.hop)
        return AudioClip(samples: Array(samples[from..<to]))
    }
}

public enum SpeechError: LocalizedError, Equatable {
    case unreadableAudio
    case tooQuiet
    case service(String)

    public var errorDescription: String? {
        switch self {
        case .unreadableAudio: "The audio could not be read."
        case .tooQuiet: "No speech was heard. Check the microphone and try again, a little louder."
        case .service(let message): message
        }
    }
}
