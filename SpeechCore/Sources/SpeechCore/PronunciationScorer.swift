import Accelerate

/// Estimates how close a recording is to several correct ones of the same phrase.
///
/// Voices differ even when all of them are right, so a plain distance says little. The scorer
/// measures how far the correct recordings are from each other, and judges by that yardstick.
public struct PronunciationScorer: Sendable {
    /// Speakers' vocal tracts differ in length, which shifts all resonances by about this much.
    private static let tractLengths = stride(from: 0.82, through: 1.22, by: 0.05).map { $0 }
    private static let bands = 26, coefficients = 12
    /// Comparing more frames than this takes long and adds nothing.
    private static let maximumFrames = 300

    private let references: [[[Float]]]
    private let yardstick: Float

    /// Needs at least three trimmed recordings by different voices.
    public init?(references clips: [AudioClip]) {
        guard clips.count >= 3 else { return nil }
        let step = Self.step(for: clips)
        let references = clips.map { Self.features(Self.spectra($0), step: step) }
        self.references = references
        let distances = clips.indices.map { index in
            Self.distance(clips[index], to: references.indices.filter { $0 != index }.map { references[$0] }, step: step)
        }.sorted()
        yardstick = distances[distances.count / 2]
        guard yardstick > 0, yardstick.isFinite else { return nil }
    }

    /// From 0 to 100. The recording must be trimmed.
    public func score(_ clip: AudioClip) -> Int {
        Self.score(ratio: ratio(clip))
    }

    /// 1 when the recording is as close to the references as they are to each other.
    func ratio(_ clip: AudioClip) -> Double {
        let step = max(1, Int((Double(clip.samples.count) / Double(AudioClip.hop * Self.maximumFrames)).rounded(.up)))
        return Double(Self.distance(clip, to: references, step: step) / yardstick)
    }

    /// Set with recordings of ten words by people and by computer voices. Typical ratios were
    /// 1.08 for people saying the word right, 1.26 for misreadings and 1.40 for other words.
    static func score(ratio: Double) -> Int {
        Int((100 / (1 + exp((ratio - 1.27) / 0.07))).rounded())
    }

    private static func step(for clips: [AudioClip]) -> Int {
        let frames = clips.map { $0.samples.count / AudioClip.hop }.max() ?? 0
        return max(1, Int((Double(frames) / Double(maximumFrames)).rounded(.up)))
    }

    /// Average distance to the three closest references, so that one odd voice or accent does not count.
    private static func distance(_ clip: AudioClip, to references: [[[Float]]], step: Int) -> Float {
        let spectra = spectra(clip)
        let variants = tractLengths.map { features(spectra, step: step, tractLength: $0) }
        let closest = references.map { reference in
            variants.map { Alignment.align(reference, $0).averageCost }.min() ?? .infinity
        }.sorted().prefix(3)
        return closest.reduce(0, +) / Float(closest.count)
    }

    // MARK: - Features

    private static func spectra(_ clip: AudioClip) -> [[Float]] {
        // Lifts the high frequencies, which carry much of the difference between consonants.
        var samples = clip.samples
        for i in stride(from: samples.count - 1, to: 0, by: -1) { samples[i] -= 0.95 * samples[i - 1] }
        return Alignment.powerSpectra(samples)
    }

    /// Cepstral coefficients and their change over time, without the recording's average sound.
    private static func features(_ spectra: [[Float]], step: Int, tractLength: Double = 1) -> [[Float]] {
        guard let peak = spectra.map({ vDSP.sum($0) }).max() else { return [] }
        let filters = Alignment.melFilters(bands: bands, from: 100, to: 6500, stretch: tractLength)
        let cosines = (1...coefficients).map { k -> [Float] in
            // Evens out the coefficients, which get smaller and smaller.
            let lift = (1 + 6 * sin(.pi * Double(k) / Double(coefficients))) / 4
            return (0..<bands).map { band in
                Float(lift * cos(.pi * Double(k) * (Double(band) + 0.5) / Double(bands)) / Double(bands).squareRoot())
            }
        }
        var frames = spectra.map { spectrum -> [Float] in
            let energies = filters.map { filter in
                log(filter.reduce(Float(0)) { $0 + $1.1 * spectrum[$1.0] } + peak * 1e-5)
            }
            return cosines.map { vDSP.dot($0, energies) }
        }
        for k in 0..<coefficients {
            let mean = frames.reduce(0) { $0 + $1[k] } / Float(frames.count)
            for i in frames.indices { frames[i][k] -= mean }
        }
        return stride(from: 0, to: frames.count, by: step).map { i in
            let before = frames[max(0, i - 3)], after = frames[min(frames.count - 1, i + 3)]
            return frames[i] + vDSP.multiply(0.7, vDSP.subtract(after, before))
        }
    }
}
