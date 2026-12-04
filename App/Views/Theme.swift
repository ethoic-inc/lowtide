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

/// The main action: an amber capsule with night-teal text (11:1 contrast).
struct PrimaryButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline)
            .foregroundStyle(Theme.night)
            .frame(maxWidth: .infinity, minHeight: 50)
            .padding(.horizontal, Theme.l)
            .background(Theme.amber, in: .capsule)
            .opacity(isEnabled ? (configuration.isPressed ? 0.8 : 1) : 0.45)
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(.snappy(duration: 0.15), value: configuration.isPressed)
    }
}

/// The action beside the main one: a quiet tinted capsule.
struct SecondaryButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline)
            .foregroundStyle(.tint)
            .frame(maxWidth: .infinity, minHeight: 50)
            .padding(.horizontal, Theme.l)
            .background(.tint.opacity(0.14), in: .capsule)
            .opacity(isEnabled ? (configuration.isPressed ? 0.7 : 1) : 0.45)
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(.snappy(duration: 0.15), value: configuration.isPressed)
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
