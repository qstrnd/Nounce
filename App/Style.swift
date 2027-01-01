import SwiftUI

extension Color {
    static func adaptive(light: UInt32, dark: UInt32) -> Color {
        // Sendable, because SwiftUI also asks for colors on its rendering thread, during animations.
        Color(uiColor: UIColor { @Sendable traits in
            let hex = traits.userInterfaceStyle == .dark ? dark : light
            return UIColor(red: CGFloat(hex >> 16 & 255) / 255, green: CGFloat(hex >> 8 & 255) / 255,
                           blue: CGFloat(hex & 255) / 255, alpha: 1)
        })
    }

    /// The two voices, on charts and as the light behind them.
    static let referenceVoice = adaptive(light: 0x257de0, dark: 0x338ced)
    static let userVoice = adaptive(light: 0xf47230, dark: 0xe76624)

    /// The app icon's colors.
    static let amber = adaptive(light: 0xffa63f, dark: 0xffa63f)
    static let coral = adaptive(light: 0xfb5a5a, dark: 0xfb5a5a)
    static let raspberry = adaptive(light: 0xe0358c, dark: 0xe0358c)
}

extension ShapeStyle where Self == LinearGradient {
    static var warm: LinearGradient {
        LinearGradient(gradient: Gradient(colors: [.amber, .coral, .raspberry]),
                       startPoint: .topLeading, endPoint: .bottomTrailing)
    }
}

/// Colored light behind a screen. The glass on top picks it up.
struct LitBackground: View {
    struct Glow: Equatable {
        let color: Color
        let source: UnitPoint
        /// From 0 to 1.
        var strength: Double
    }

    let glows: [Glow]
    @Environment(\.colorScheme) private var colorScheme

    static let app = [
        Glow(color: .amber, source: UnitPoint(x: 0.05, y: 0.05), strength: 0.8),
        Glow(color: .raspberry, source: UnitPoint(x: 1, y: 0.35), strength: 0.6),
        Glow(color: .coral, source: UnitPoint(x: 0.1, y: 0.95), strength: 0.5),
    ]

    var body: some View {
        GeometryReader { proxy in
            let radius = max(proxy.size.width, proxy.size.height) * 0.55
            ZStack {
                colorScheme == .dark ? Color.black : Color(.systemGroupedBackground)
                ForEach(glows.indices, id: \.self) { index in
                    let glow = glows[index]
                    Circle()
                        .fill(RadialGradient(colors: [glow.color, glow.color.opacity(0)],
                                             center: .center, startRadius: 0, endRadius: radius))
                        .frame(width: radius * 2, height: radius * 2)
                        .position(x: proxy.size.width * glow.source.x, y: proxy.size.height * glow.source.y)
                        .opacity(glow.strength * (colorScheme == .dark ? 0.45 : 0.5))
                }
            }
        }
        .ignoresSafeArea()
        .accessibilityHidden(true)
    }
}

struct PressedScale: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.93 : 1)
            .animation(.spring(duration: 0.25), value: configuration.isPressed)
    }
}

extension View {
    func glassCard() -> some View {
        padding(18)
            .frame(maxWidth: .infinity, alignment: .leading)
            .glassEffect(in: .rect(cornerRadius: 32))
    }

    /// Glass must not lie on glass, so controls on a card are softly filled instead.
    func cardControl() -> some View {
        background(.primary.opacity(0.07), in: .capsule)
    }
}

struct SectionTitle: View {
    let text: String

    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text)
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityAddTraits(.isHeader)
    }
}

struct ErrorBanner: View {
    let message: String

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
            Text(message).font(.subheadline).frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(14)
        .glassEffect(in: .rect(cornerRadius: 20))
    }
}

/// Chooses between options with a dark capsule that slides to the chosen one.
struct CapsulePicker<Value: Hashable>: View {
    struct Option {
        let value: Value
        let title: String
        let symbol: String
    }

    @Binding var selection: Value
    let options: [Option]
    @Namespace private var namespace

    var body: some View {
        HStack(spacing: 0) {
            ForEach(options, id: \.value) { option in
                let isSelected = selection == option.value
                Button { withAnimation(.snappy) { selection = option.value } } label: {
                    Label(option.title, systemImage: option.symbol)
                        .font(.subheadline.weight(.semibold))
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                        .foregroundStyle(isSelected ? Color(.systemBackground) : Color(.label))
                        .frame(maxWidth: .infinity, minHeight: 40)
                        .background {
                            if isSelected {
                                Capsule().fill(Color(.label)).matchedGeometryEffect(id: "selection", in: namespace)
                            }
                        }
                        .contentShape(.capsule)
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
        }
        .padding(4)
        .glassEffect(in: .capsule)
    }
}

/// Places views one after another and continues on the next line when a line is full.
nonisolated struct FlowLayout: Layout {
    var spacing: CGFloat = 8
    var isCentered = false

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let rows = rows(width: proposal.width ?? .infinity, subviews)
        let width = rows.map(\.width).max() ?? 0
        return CGSize(width: proposal.width.map { isCentered ? $0 : min($0, width) } ?? width,
                      height: rows.reduce(0) { $0 + $1.height } + spacing * CGFloat(max(rows.count - 1, 0)))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for row in rows(width: bounds.width, subviews) {
            var x = bounds.minX + (isCentered ? (bounds.width - row.width) / 2 : 0)
            for (index, size) in row.items {
                subviews[index].place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
                x += size.width + spacing
            }
            y += row.height + spacing
        }
    }

    private struct Row {
        var items: [(index: Int, size: CGSize)] = []
        var width: CGFloat = 0
        var height: CGFloat = 0
    }

    private func rows(width: CGFloat, _ subviews: Subviews) -> [Row] {
        var rows = [Row()]
        for index in subviews.indices {
            var size = subviews[index].sizeThatFits(.unspecified)
            size.width = min(size.width, width)
            let isFirst = rows[rows.count - 1].items.isEmpty
            if !isFirst, rows[rows.count - 1].width + spacing + size.width > width { rows.append(Row()) }
            let last = rows.count - 1
            rows[last].width += (rows[last].items.isEmpty ? 0 : spacing) + size.width
            rows[last].height = max(rows[last].height, size.height)
            rows[last].items.append((index, size))
        }
        return rows
    }
}
