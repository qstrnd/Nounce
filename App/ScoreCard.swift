import SwiftUI

/// The score in words.
enum Verdict {
    case right, close, off

    init(score: Int) {
        self = score >= 80 ? .right : score >= 55 ? .close : .off
    }

    var title: String {
        switch self {
        case .right: "Sounds right"
        case .close: "Close"
        case .off: "Listen again"
        }
    }

    var advice: String {
        switch self {
        case .right: "Very much like the other voices. Small slips can go unnoticed."
        case .close: "Something differs. Play both and compare."
        case .off: "This sounds different. Listen slowly, then try again."
        }
    }
}

/// A ring that fills with the score.
struct ScoreRing: View {
    let score: Int?
    var size: CGFloat = 84

    var body: some View {
        ZStack {
            Circle().stroke(.primary.opacity(0.08), lineWidth: size * 0.11)
            if let score {
                Circle()
                    .trim(from: 0, to: max(0.02, Double(score) / 100))
                    .stroke(.warm, style: StrokeStyle(lineWidth: size * 0.11, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                Text("\(score)%")
                    .font(.system(size: size * 0.27, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .contentTransition(.numericText())
            } else {
                ProgressView()
            }
        }
        .padding(size * 0.055)
        .frame(width: size, height: size)
    }
}

struct ScoreCard: View {
    /// Nil while it is being worked out.
    let score: Int?

    var body: some View {
        HStack(spacing: 18) {
            ScoreRing(score: score)
            VStack(alignment: .leading, spacing: 4) {
                Text(score.map { Verdict(score: $0).title } ?? "Comparing…").font(.title2.bold())
                Text(score.map { Verdict(score: $0).advice } ?? "Checking your word against several voices.")
                    .font(.subheadline).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .glassCard()
        .animation(.smooth(duration: 0.6), value: score)
        .sensoryFeedback(.success, trigger: score) { _, new in (new ?? 0) >= 80 }
        .accessibilityElement(children: .combine)
    }
}
