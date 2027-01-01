import Accelerate

/// Finds the fundamental frequency of each 10 ms frame by normalised autocorrelation.
public enum PitchTracker {
    static let window = 400 // 25 ms, short enough to follow a fast fall
    static let minLag = Int(AudioClip.sampleRate / 450)
    static let maxLag = Int(AudioClip.sampleRate / 65)

    /// Hz per frame; nil where the sound is unvoiced (such as "sh") or silent.
    public static func track(_ clip: AudioClip) -> [Double?] {
        let levels = clip.envelope
        guard let peak = levels.max(), peak > 0 else { return levels.map { _ in nil } }

        // Zero padding centres each window on its frame.
        let side = (window + maxLag) / 2
        let padded = [Float](repeating: 0, count: side) + clip.samples
            + [Float](repeating: 0, count: side + window)
        let candidates = levels.indices.map { frame -> [Candidate] in
            guard levels[frame] > peak * 0.04 else { return [] }
            return self.candidates(in: padded, at: frame * AudioClip.hop + AudioClip.hop / 2)
        }
        return dropShortRuns(medianFiltered(bestPath(candidates)))
    }

    private struct Candidate {
        let hz: Double
        /// How periodic the sound is at this pitch, from 0 to 1.
        let strength: Double
    }

    private static func candidates(in x: [Float], at start: Int) -> [Candidate] {
        x.withUnsafeBufferPointer { buffer in
            let base = buffer.baseAddress! + start
            let n = vDSP_Length(window)
            var energy0: Float = 0
            vDSP_svesq(base, 1, &energy0, n)
            guard energy0 > 0 else { return [] }

            var scores = [Float](repeating: 0, count: maxLag + 2)
            for lag in (minLag - 1)...(maxLag + 1) {
                var cross: Float = 0, energy: Float = 0
                vDSP_dotpr(base, 1, base + lag, 1, &cross, n)
                vDSP_svesq(base + lag, 1, &energy, n)
                scores[lag] = energy > 0 ? cross / (energy0 * energy).squareRoot() : 0
            }
            return (minLag...maxLag).filter {
                scores[$0] > 0.3 && scores[$0] > scores[$0 - 1] && scores[$0] >= scores[$0 + 1]
            }.map { lag in
                let (a, b, c) = (scores[lag - 1], scores[lag], scores[lag + 1])
                let curve = a - 2 * b + c
                let shift = curve == 0 ? 0 : 0.5 * (a - c) / curve
                return Candidate(hz: AudioClip.sampleRate / Double(Float(lag) + shift), strength: Double(b))
            }
        }
    }

    /// A single frame often looks equally good at half, double or a formant of the true pitch.
    /// A voice cannot jump like that within 10 ms, so choose the smoothest strong path overall.
    private static func bestPath(_ frames: [[Candidate]]) -> [Double?] {
        let unvoicedScore = 0.55, voicingChange = 0.14, jumpPerOctave = 1.0, highPitchBonus = 0.03
        var totals = [0.0] // Index 0 is "unvoiced"; candidate k is at k + 1.
        var previous: [Candidate] = []
        var origins: [[Int]] = []
        for frame in frames {
            var next: [Double] = [], origin: [Int] = []
            for state in 0...frame.count {
                // Multiples of the true period score almost as well, so lean towards higher pitch.
                let own = state == 0 ? unvoicedScore
                    : frame[state - 1].strength + highPitchBonus * log2(frame[state - 1].hz / 65)
                let options = totals.indices.map { from -> Double in
                    switch (from, state) {
                    case (0, 0): totals[0]
                    case (0, _), (_, 0): totals[from] - voicingChange
                    default: totals[from] - jumpPerOctave * abs(log2(frame[state - 1].hz / previous[from - 1].hz))
                    }
                }
                let best = options.indices.max { options[$0] < options[$1] }!
                next.append(options[best] + own)
                origin.append(best)
            }
            totals = next
            previous = frame
            origins.append(origin)
        }
        var state = totals.indices.max { totals[$0] < totals[$1] }!
        var result = [Double?](repeating: nil, count: frames.count)
        for i in frames.indices.reversed() {
            if state > 0 { result[i] = frames[i][state - 1].hz }
            state = origins[i][state]
        }
        return result
    }

    private static func medianFiltered(_ values: [Double?]) -> [Double?] {
        values.indices.map { i in
            guard values[i] != nil else { return nil }
            let near = values[max(0, i - 2)...min(values.count - 1, i + 2)].compactMap { $0 }.sorted()
            return near[near.count / 2]
        }
    }

    private static func dropShortRuns(_ values: [Double?]) -> [Double?] {
        var result = values
        var start = 0
        for i in 0...values.count where i == values.count || values[i] == nil {
            if i - start < 4 { for j in start..<i { result[j] = nil } }
            start = i + 1
        }
        return result
    }
}
