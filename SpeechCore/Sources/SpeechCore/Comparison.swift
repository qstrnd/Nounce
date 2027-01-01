import Foundation

/// One voice, ready to draw. Arrays hold one value per 10 ms frame.
public struct VoiceTrace: Sendable {
    /// Semitones above or below this speaker's own middle pitch, so that
    /// high and low voices can be compared. Nil where there is no pitch.
    public let pitch: [Double?]
    /// Loudness from 0 to 1.
    public let loudness: [Double]
    public let duration: Double
    /// Semitones between the low and high ends of the voice, ignoring outliers.
    public let pitchRange: Double?

    public init(_ clip: AudioClip) {
        let hz = PitchTracker.track(clip)
        let voiced = hz.compactMap { $0 }.sorted()
        if voiced.isEmpty {
            pitch = hz
            pitchRange = nil
        } else {
            let middle = voiced[voiced.count / 2]
            pitch = hz.map { $0.map { 12 * log2($0 / middle) } }
            let low = voiced[voiced.count / 20], high = voiced[voiced.count - 1 - voiced.count / 20]
            pitchRange = 12 * log2(high / low)
        }
        let levels = clip.envelope
        let peak = max(levels.max() ?? 0, .leastNormalMagnitude)
        loudness = levels.map { Double($0 / peak) }
        duration = clip.duration
    }
}

public struct Comparison: Sendable {
    public let reference: VoiceTrace
    public let user: VoiceTrace
    /// The user's voice moved onto the reference's timeline, sound by sound.
    public let alignedPitch: [Double?]
    public let alignedLoudness: [Double]

    /// Both clips should already be trimmed.
    public init(reference: AudioClip, user: AudioClip) {
        let referenceTrace = VoiceTrace(reference), userTrace = VoiceTrace(user)
        var matches = [[Int]](repeating: [], count: referenceTrace.pitch.count)
        for (r, u) in Alignment.path(reference: reference, user: user) { matches[r].append(u) }

        self.reference = referenceTrace
        self.user = userTrace
        alignedPitch = matches.map { frames in
            let voiced = frames.compactMap { userTrace.pitch[$0] }
            guard !voiced.isEmpty, voiced.count * 2 >= frames.count else { return nil }
            return voiced.reduce(0, +) / Double(voiced.count)
        }
        alignedLoudness = matches.map { frames in
            frames.isEmpty ? 0 : frames.reduce(0) { $0 + userTrace.loudness[$1] } / Double(frames.count)
        }
    }
}
