import Accelerate

/// Matches moments in one recording to the same sounds in another (dynamic time warping).
enum Alignment {
    static let bands = 20

    /// Pairs of (reference frame, user frame), in time order.
    static func path(reference: AudioClip, user: AudioClip) -> [(Int, Int)] {
        align(features(reference), features(user)).path
    }

    static func align(_ a: [[Float]], _ b: [[Float]]) -> (path: [(Int, Int)], averageCost: Float) {
        let n = a.count, m = b.count
        guard n > 0, m > 0 else { return ([], .infinity) }

        var previous = [Float](repeating: .infinity, count: m)
        var steps = [UInt8](repeating: 0, count: n * m)
        var costs = [Float](repeating: 0, count: n * m)
        for i in 0..<n {
            var current = [Float](repeating: .infinity, count: m)
            for j in 0..<m {
                let cost = vDSP.distanceSquared(a[i], b[j]).squareRoot()
                costs[i * m + j] = cost
                if i == 0 && j == 0 { current[0] = cost; continue }
                let diagonal = i > 0 && j > 0 ? previous[j - 1] + cost : .infinity
                // Stretching costs a little more than moving through both at the same speed.
                let up = i > 0 ? previous[j] + cost * 1.1 : .infinity
                let left = j > 0 ? current[j - 1] + cost * 1.1 : .infinity
                let best = min(diagonal, up, left)
                current[j] = best
                steps[i * m + j] = best == diagonal ? 0 : best == up ? 1 : 2
            }
            previous = current
        }

        var (i, j) = (n - 1, m - 1)
        var path = [(i, j)]
        while i > 0 || j > 0 {
            switch steps[i * m + j] {
            case 0: i -= 1; j -= 1
            case 1: i -= 1
            default: j -= 1
            }
            path.append((i, j))
        }
        let total = path.reduce(Float(0)) { $0 + costs[$1.0 * m + $1.1] }
        return (path.reversed(), total / Float(path.count))
    }

    /// Log mel-band energies, with each band's average removed so that
    /// microphone and voice differences matter less than the sounds themselves.
    static func features(_ clip: AudioClip) -> [[Float]] {
        let filters = melFilters(bands: bands, from: 100, to: 7600)
        var frames = powerSpectra(clip.samples).map { spectrum in
            filters.map { filter in log(filter.reduce(Float(0)) { $0 + $1.1 * spectrum[$1.0] } + 1e-3) }
        }
        for band in 0..<bands {
            let mean = frames.reduce(0) { $0 + $1[band] } / Float(max(frames.count, 1))
            for i in frames.indices { frames[i][band] -= mean }
        }
        return frames
    }

    private static let size = 512

    /// The power of each frequency, for every 10 ms.
    static func powerSpectra(_ samples: [Float]) -> [[Float]] {
        guard let fft = try? vDSP.DiscreteFourierTransform(
            count: size, direction: .forward, transformType: .complexComplex, ofType: Float.self)
        else { return [] }
        let window = vDSP.window(ofType: Float.self, usingSequence: .hanningDenormalized,
                                 count: size, isHalfWindow: false)
        let zeros = [Float](repeating: 0, count: size)
        let padded = [Float](repeating: 0, count: size / 2) + samples + zeros
        return stride(from: 0, to: samples.count, by: AudioClip.hop).map { start in
            let input = vDSP.multiply(Array(padded[start..<(start + size)]), window)
            let (real, imaginary) = fft.transform(real: input, imaginary: zeros)
            return (0...(size / 2)).map { real[$0] * real[$0] + imaginary[$0] * imaginary[$0] }
        }
    }

    /// For each band, the frequencies that belong to it and how much they count.
    /// `stretch` moves all bands up or down together.
    static func melFilters(bands: Int, from lowest: Double, to highest: Double, stretch: Double = 1) -> [[(Int, Float)]] {
        func mel(_ hz: Double) -> Double { 2595 * log10(1 + hz / 700) }
        func hz(_ mel: Double) -> Double { 700 * (pow(10, mel / 2595) - 1) }
        let low = mel(lowest), high = mel(highest), last = size / 2
        let edges = (0...(bands + 1)).map {
            min(Double(last), hz(low + (high - low) * Double($0) / Double(bands + 1))
                * stretch * Double(size) / AudioClip.sampleRate)
        }
        return (1...bands).map { b in
            (Int(edges[b - 1])...min(last, Int(edges[b + 1].rounded(.up)))).compactMap { bin in
                let x = Double(bin)
                let weight = x <= edges[b] ? (x - edges[b - 1]) / (edges[b] - edges[b - 1])
                                           : (edges[b + 1] - x) / (edges[b + 1] - edges[b])
                return weight > 0 ? (bin, Float(weight)) : nil
            }
        }
    }
}
