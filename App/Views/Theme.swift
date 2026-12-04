import SwiftUI

/// Lowtide's look, from the app icon: a night-teal sea, moonlight, and one warm
/// amber where the moon meets the water. Amber marks the main action on a
/// screen (Play) and what's playing; teal is everything else you can tap.
enum Theme {
    // Colors from Brand/README.md.
    static let night = Color(red: 0x03 / 255, green: 0x1A / 255, blue: 0x23 / 255)
    static let sea = Color(red: 0x08 / 255, green: 0x33 / 255, blue: 0x3E / 255)
    static let shallows = Color(red: 0x16 / 255, green: 0x71 / 255, blue: 0x7A / 255)
    static let moonlight = Color(red: 0xFB / 255, green: 0xFF / 255, blue: 0xFE / 255)
    static let amber = Color(red: 0xFF / 255, green: 0xC0 / 255, blue: 0x7A / 255)
    /// Amber's lit top and shaded bottom, for filled buttons that read as solid
    /// rather than pastel.
    static let amberDeep = Color(red: 0xF5 / 255, green: 0xA2 / 255, blue: 0x4E / 255)
    static let amberFill = LinearGradient(colors: [amber, amberDeep], startPoint: .top, endPoint: .bottom)
    /// Teal tiles (Library categories, the Shuffle card).
    static let seaFill = LinearGradient(colors: [Color(red: 0x1E / 255, green: 0x86 / 255, blue: 0x8F / 255), sea], startPoint: .topLeading, endPoint: .bottomTrailing)

    /// Night sky to sea, for full-screen dark surfaces.
    static let nightGradient = LinearGradient(colors: [shallows, sea, night], startPoint: .top, endPoint: .bottom)

    // Spacing: 4, 8, 12, 16, 24, 32.
    static let xs: CGFloat = 4
    static let s: CGFloat = 8
    static let m: CGFloat = 12
    static let l: CGFloat = 16
    static let xl: CGFloat = 24
    static let xxl: CGFloat = 32

    // Corner radii: row artwork, tiles, cards and hero art.
    static let rowArt: CGFloat = 6
    static let tile: CGFloat = 10
    static let card: CGFloat = 16

    /// Row artwork edge, so every list lines up.
    static let rowArtSize: CGFloat = 48
}

/// The main action: an amber capsule with night-teal text (11:1 contrast). Lit
/// from above, with a soft amber glow that tucks in as you press.
struct PrimaryButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        let pressed = configuration.isPressed
        configuration.label
            .font(.body.weight(.semibold))
            .foregroundStyle(Theme.night)
            .frame(maxWidth: .infinity, minHeight: 50)
            .padding(.horizontal, Theme.l)
            .background {
                Capsule(style: .continuous)
                    .fill(Theme.amberFill)
                    .overlay {
                        Capsule(style: .continuous)
                            .strokeBorder(LinearGradient(colors: [.white.opacity(0.55), .white.opacity(0)], startPoint: .top, endPoint: .center), lineWidth: 1)
                    }
                    .shadow(color: Theme.amberDeep.opacity(isEnabled ? (pressed ? 0.18 : 0.38) : 0), radius: pressed ? 4 : 12, y: pressed ? 2 : 6)
            }
            .contentShape(.capsule)
            .opacity(isEnabled ? 1 : 0.45)
            .scaleEffect(pressed ? 0.96 : 1)
            .animation(Motion.pressed(pressed), value: pressed)
            .sensoryFeedback(.impact(weight: .light, intensity: 0.7), trigger: pressed) { _, now in now }
    }
}

/// The action beside the main one: a crisp outlined capsule in the tint.
struct SecondaryButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        let pressed = configuration.isPressed
        configuration.label
            .font(.body.weight(.semibold))
            .foregroundStyle(.tint)
            .frame(maxWidth: .infinity, minHeight: 50)
            .padding(.horizontal, Theme.l)
            .background {
                Capsule(style: .continuous)
                    .fill(.tint.opacity(pressed ? 0.16 : 0.08))
                    .overlay { Capsule(style: .continuous).strokeBorder(.tint.opacity(0.28), lineWidth: 1) }
            }
            .contentShape(.capsule)
            .opacity(isEnabled ? 1 : 0.45)
            .scaleEffect(pressed ? 0.96 : 1)
            .animation(Motion.pressed(pressed), value: pressed)
            .sensoryFeedback(.impact(weight: .light, intensity: 0.5), trigger: pressed) { _, now in now }
    }
}

extension ButtonStyle where Self == PrimaryButtonStyle {
    static var lowtidePrimary: PrimaryButtonStyle { PrimaryButtonStyle() }
}

extension ButtonStyle where Self == SecondaryButtonStyle {
    static var lowtideSecondary: SecondaryButtonStyle { SecondaryButtonStyle() }
}

/// The icon in miniature: a moon resting on the water, its reflection a wave.
struct MoonMark: View {
    var size: CGFloat = 64
    /// Lets the reflection ripple, for loading.
    var animating = false
    /// The reflection's color.
    var tint: Color = Theme.moonlight

    private let wave: [CGFloat] = [0.18, 0.42, 0.66, 0.86, 1, 0.86, 0.66, 0.42, 0.18]

    var body: some View {
        let barWidth = size / 16
        VStack(spacing: size * 0.06) {
            Circle()
                .fill(LinearGradient(colors: [Theme.moonlight, Color(red: 0.75, green: 0.94, blue: 0.92)], startPoint: .top, endPoint: .bottom))
                .overlay(alignment: .bottom) {
                    Capsule().fill(Theme.amber).frame(width: size * 0.34, height: size * 0.05)
                }
                .frame(width: size * 0.5, height: size * 0.5)
            TimelineView(.animation(paused: !animating)) { context in
                let t = context.date.timeIntervalSinceReferenceDate
                HStack(spacing: barWidth * 0.8) {
                    ForEach(wave.indices, id: \.self) { i in
                        let ripple = animating ? 0.75 + 0.25 * sin(t * 4 + Double(i) * 0.7) : 1
                        Capsule()
                            .fill(tint.opacity(0.85))
                            .frame(width: barWidth, height: max(barWidth, size * 0.32 * wave[i] * ripple))
                    }
                }
                .frame(height: size * 0.32, alignment: .top)
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

/// A shelf or section title, with an optional See All link.
struct SectionHeader<Destination: View>: View {
    let title: String
    @ViewBuilder var destination: () -> Destination

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title).font(.title3.bold())
                .accessibilityAddTraits(.isHeader)
            Spacer()
            if Destination.self != EmptyView.self {
                NavigationLink {
                    destination()
                } label: {
                    HStack(spacing: 2) {
                        Text("See All")
                        Image(systemName: "chevron.right").imageScale(.small)
                    }
                    .font(.subheadline.weight(.medium))
                }
                .accessibilityLabel("See all \(title)")
            }
        }
        .padding(.horizontal, Theme.l)
    }
}

extension SectionHeader where Destination == EmptyView {
    init(_ title: String) {
        self.title = title
        self.destination = { EmptyView() }
    }
}

/// Animated bars on whatever is playing now.
struct PlayingIndicator: View {
    let isPlaying: Bool

    var body: some View {
        Image(systemName: "waveform")
            .symbolEffect(.variableColor.iterative, isActive: isPlaying)
            .accessibilityLabel(isPlaying ? "Playing" : "Paused")
    }
}
