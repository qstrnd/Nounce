import Charts
import SpeechCore
import SwiftUI

struct ComparisonView: View {
    let reference: VoiceTrace
    let comparison: Comparison?
    let referenceName: String
    @AppStorage("matchTiming") private var matchTiming = true
    @State private var selectedTime: Double?

    private var userPitch: [Double?] {
        guard let comparison else { return [] }
        return matchTiming ? comparison.alignedPitch : comparison.user.pitch
    }
    private var userLoudness: [Double] {
        guard let comparison else { return [] }
        return matchTiming ? comparison.alignedLoudness : comparison.user.loudness
    }
    private var length: Double {
        max(reference.duration, matchTiming ? 0 : comparison?.user.duration ?? 0)
    }

    var body: some View {
        VStack(spacing: 16) {
            VStack(alignment: .leading, spacing: 14) {
                header
                explained("Melody", "The line goes up when the voice gets higher.")
                melody
                explained("Loudness", "Longer bars are louder.")
                VoiceBars(reference: reference.loudness, user: userLoudness, length: length)
                    .frame(height: 96)
                if comparison == nil {
                    Text("Tap the microphone and say it. Your voice appears here in orange.")
                        .font(.subheadline).foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: .infinity)
                }
            }
            .glassCard()
            if let comparison {
                VStack(spacing: 10) {
                    CapsulePicker(selection: $matchTiming, options: [
                        .init(value: true, title: "Same Speed", symbol: "equal"),
                        .init(value: false, title: "My Speed", symbol: "timer"),
                    ])
                    Text(matchTiming
                         ? "Your voice is stretched to the same speed, so the same sounds sit above each other."
                         : "Your voice as you said it. If orange ends later, you were slower.")
                        .font(.footnote).foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 12)
                }
                tiles(comparison)
            }
        }
        .animation(.smooth(duration: 0.4), value: matchTiming)
    }

    private func explained(_ title: String, _ text: String) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(title).font(.headline)
            Text(text).font(.footnote).foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
    }

    // MARK: - Melody

    private var header: some View {
        HStack(spacing: 8) {
            chip(referenceName, .referenceVoice, value: selectedTime.map { readout(reference.pitch, at: $0) })
            if comparison != nil {
                chip("You", .userVoice, value: selectedTime.map { readout(userPitch, at: $0) })
            }
            Spacer(minLength: 0)
            if let selectedTime {
                Text("\(selectedTime.formatted(.number.precision(.fractionLength(2)))) s")
                    .font(.subheadline).monospacedDigit().foregroundStyle(.secondary)
            }
        }
    }

    private func chip(_ name: String, _ color: Color, value: String?) -> some View {
        HStack(spacing: 8) {
            Circle().fill(color).frame(width: 12, height: 12)
            Text(value ?? name).monospacedDigit().lineLimit(1)
        }
        .font(.subheadline.weight(.semibold))
        .padding(.horizontal, 12)
        .frame(height: 34)
        .cardControl()
        .accessibilityLabel(value.map { "\(name), \($0)" } ?? name)
    }

    private var melody: some View {
        Chart {
            // The middle of each speaker's own voice.
            RuleMark(y: .value("Semitones", 0))
                .foregroundStyle(.primary.opacity(0.15))
                .lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 5]))
            line(reference.pitch, name: "reference", .referenceVoice)
            line(userPitch, name: "user", .userVoice)
            if let selectedTime {
                RuleMark(x: .value("Time", selectedTime))
                    .foregroundStyle(.primary.opacity(0.5))
                    .lineStyle(StrokeStyle(lineWidth: 1.5, lineCap: .round))
            }
        }
        .chartXScale(domain: 0...length)
        .chartYScale(domain: pitchDomain)
        .chartXSelection(value: $selectedTime)
        .chartYAxis(.hidden)
        .chartXAxis(.hidden)
        .overlay(alignment: .topTrailing) { Text("higher ↑").font(.caption2).foregroundStyle(.secondary) }
        .overlay(alignment: .bottomLeading) { Text("lower ↓").font(.caption2).foregroundStyle(.secondary) }
        .frame(height: 190)
        .accessibilityLabel("Melody: pitch of the reference voice and your voice over time")
    }

    /// At least an octave, so small wobbles do not look like large mistakes.
    private var pitchDomain: ClosedRange<Double> {
        let values = (reference.pitch + userPitch).compactMap { $0 }
        return min(-6, (values.min() ?? 0) - 1)...max(6, (values.max() ?? 0) + 1)
    }

    /// Each unbroken stretch of voice is its own line, so gaps stay gaps.
    @ChartContentBuilder private func line(_ pitch: [Double?], name: String, _ color: Color) -> some ChartContent {
        let points = Self.points(pitch)
        // A wide, faint line below makes the thin one glow.
        ForEach([14.0, 4.0], id: \.self) { width in
            ForEach(points, id: \.id) { point in
                LineMark(x: .value("Time", Double(point.id) * AudioClip.frameDuration),
                         y: .value("Semitones", point.value),
                         series: .value("Part", "\(name)-\(width)-\(point.run)"))
                    .foregroundStyle(color.opacity(width > 4 ? 0.18 : 1))
                    .lineStyle(StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round))
            }
        }
    }

    private static func points(_ pitch: [Double?]) -> [(id: Int, run: Int, value: Double)] {
        var run = 0
        return pitch.enumerated().compactMap { index, value in
            guard let value else { run += 1; return nil }
            return (index, run, value)
        }
    }

    private func readout(_ pitch: [Double?], at time: Double) -> String {
        let index = Int(time / AudioClip.frameDuration)
        guard pitch.indices.contains(index), let value = pitch[index] else { return "–" }
        return "\(value.formatted(.number.precision(.fractionLength(1)).sign(strategy: .always()))) st"
    }

    // MARK: - In words

    private func tiles(_ comparison: Comparison) -> some View {
        func seconds(_ value: Double) -> String { value.formatted(.number.precision(.fractionLength(2))) }
        let reference = comparison.reference, user = comparison.user
        let slower = user.duration / reference.duration - 1
        let speed = abs(slower) < 0.12 ? "About the same"
            : "\(abs(slower).formatted(.percent.precision(.fractionLength(0)))) \(slower > 0 ? "longer" : "shorter")"
        return HStack(spacing: 12) {
            tile("Length", speed, "You \(seconds(user.duration)) s, \(referenceName) \(seconds(reference.duration)) s")
            if let mine = user.pitchRange, let theirs = reference.pitchRange {
                let melody = abs(mine - theirs) < 3 ? "Equally lively" : mine < theirs ? "Flatter" : "Livelier"
                tile("Melody", melody, "You move \(Int(mine.rounded())) semitones, \(referenceName) \(Int(theirs.rounded()))")
            }
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private func tile(_ title: String, _ verdict: String, _ detail: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            SectionTitle(title)
            Text(verdict).font(.title3.bold()).fixedSize(horizontal: false, vertical: true)
            Text(detail).font(.caption).foregroundStyle(.secondary)
            Spacer(minLength: 0)
        }
        .glassCard()
        .accessibilityElement(children: .combine)
    }
}

/// Loudness as rounded bars, like the app icon: the reference voice rises, the user's hangs below.
private struct VoiceBars: View {
    let reference: [Double]
    let user: [Double]
    let length: Double

    var body: some View {
        Canvas { context, size in
            let step: CGFloat = 8, width: CGFloat = 5
            let count = max(Int(size.width / step), 1)
            let isPair = !user.isEmpty
            let half = size.height / 2
            for index in 0..<count {
                let x = (CGFloat(index) + 0.5) * size.width / CGFloat(count) - width / 2
                func bar(_ levels: [Double], _ color: Color, up: Bool) {
                    guard let level = loudest(levels, bar: index, of: count) else { return }
                    let height = max(width, level * (isPair ? half - 2 : size.height))
                    let y = isPair ? (up ? half - 2 - height : half + 2) : half - height / 2
                    context.fill(Path(roundedRect: CGRect(x: x, y: y, width: width, height: height), cornerRadius: width / 2),
                                 with: .color(color))
                }
                bar(reference, .referenceVoice, up: true)
                if isPair { bar(user, .userVoice, up: false) }
            }
        }
        .accessibilityElement()
        .accessibilityLabel("Loudness of both voices over time")
    }

    nonisolated private func loudest(_ levels: [Double], bar: Int, of count: Int) -> Double? {
        let frames = length / AudioClip.frameDuration / Double(count)
        let start = Int(Double(bar) * frames), end = max(start + 1, Int(Double(bar + 1) * frames))
        guard start < levels.count else { return nil }
        return levels[start..<min(end, levels.count)].max()
    }
}
