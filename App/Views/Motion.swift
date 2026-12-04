import SwiftUI

/// Lowtide's motion: quick to press, a little bounce on release, and a light
/// tap you can feel on the buttons that change what you hear.
enum Motion {
    /// Pressing down: fast and firm.
    static let press = Animation.spring(response: 0.2, dampingFraction: 0.9)
    /// Letting go: springs back with a small overshoot.
    static let release = Animation.spring(response: 0.4, dampingFraction: 0.55)
    /// Content changing in place (a new song, a heart appearing).
    static let swap = Animation.spring(response: 0.45, dampingFraction: 0.82)

    static func pressed(_ isPressed: Bool) -> Animation { isPressed ? press : release }
}

/// Tiles, cards and anything else you tap as a whole: dips and springs back.
struct PressableButtonStyle: ButtonStyle {
    var scale: CGFloat = 0.96

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? scale : 1)
            .brightness(configuration.isPressed ? -0.03 : 0)
            .animation(Motion.pressed(configuration.isPressed), value: configuration.isPressed)
    }
}

/// Song rows in lists: a quick dim instead of a gray flash.
struct RowButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .opacity(configuration.isPressed ? 0.55 : 1)
            .scaleEffect(configuration.isPressed ? 0.985 : 1, anchor: .leading)
            .animation(Motion.pressed(configuration.isPressed), value: configuration.isPressed)
    }
}

/// Play, pause, skip: the glyph dips, a soft disc blooms behind it, and you
/// feel a light tap.
struct TransportButtonStyle: ButtonStyle {
    var diameter: CGFloat = 56
    var highlight: Color = Theme.moonlight

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .frame(width: diameter, height: diameter)
            .background {
                Circle()
                    .fill(highlight.opacity(configuration.isPressed ? 0.14 : 0))
                    .scaleEffect(configuration.isPressed ? 1 : 0.6)
            }
            .scaleEffect(configuration.isPressed ? 0.86 : 1)
            .contentShape(.circle)
            .animation(Motion.pressed(configuration.isPressed), value: configuration.isPressed)
            .sensoryFeedback(.impact(weight: .light, intensity: 0.7), trigger: configuration.isPressed) { _, pressed in pressed }
    }
}

extension ButtonStyle where Self == PressableButtonStyle {
    static var pressable: PressableButtonStyle { PressableButtonStyle() }
}

extension ButtonStyle where Self == RowButtonStyle {
    static var row: RowButtonStyle { RowButtonStyle() }
}

extension ButtonStyle where Self == TransportButtonStyle {
    static var transport: TransportButtonStyle { TransportButtonStyle() }
    static func transport(diameter: CGFloat, highlight: Color = Theme.moonlight) -> TransportButtonStyle {
        TransportButtonStyle(diameter: diameter, highlight: highlight)
    }
}

/// A heart that pops when you favorite something: it swells, settles, throws
/// a ring and a few sparks, and gives a firmer tap than unhearting does.
struct AnimatedHeart: View {
    let isOn: Bool
    var size: CGFloat = 22
    var onColor: Color = Theme.amber
    var offColor: Color = .primary
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var pops = 0

    var body: some View {
        Image(systemName: isOn ? "heart.fill" : "heart")
            .font(.system(size: size, weight: .semibold))
            .foregroundStyle(isOn ? onColor : offColor)
            .contentTransition(.symbolEffect(.replace.downUp.byLayer))
            .keyframeAnimator(initialValue: HeartPop(), trigger: pops) { content, value in
                content.scaleEffect(value.scale).rotationEffect(.degrees(value.tilt))
            } keyframes: { _ in
                KeyframeTrack(\.scale) {
                    SpringKeyframe(0.7, duration: 0.08, spring: .snappy)
                    SpringKeyframe(1.3, duration: 0.16, spring: .snappy)
                    SpringKeyframe(1, duration: 0.4, spring: .bouncy(duration: 0.4, extraBounce: 0.2))
                }
                KeyframeTrack(\.tilt) {
                    CubicKeyframe(-10, duration: 0.12)
                    CubicKeyframe(6, duration: 0.14)
                    SpringKeyframe(0, duration: 0.3)
                }
            }
            .background {
                if !reduceMotion { HeartBurst(trigger: pops, color: onColor, size: size) }
            }
            .onChange(of: isOn) { wasOn, nowOn in
                if nowOn && !wasOn && !reduceMotion { pops += 1 }
            }
            .sensoryFeedback(trigger: isOn) { _, nowOn in
                nowOn ? .impact(weight: .medium, intensity: 0.9) : .impact(weight: .light, intensity: 0.5)
            }
            .accessibilityHidden(true)
    }
}

private struct HeartPop {
    var scale: CGFloat = 1
    var tilt: Double = 0
}

/// The ring and sparks thrown off a new heart. Sits behind it and takes no taps.
private struct HeartBurst: View {
    let trigger: Int
    let color: Color
    let size: CGFloat

    var body: some View {
        // 1 means finished (invisible), so nothing shows before the first pop.
        Color.clear
            .keyframeAnimator(initialValue: 1.0, trigger: trigger) { _, progress in
                canvas(progress)
            } keyframes: { _ in
                KeyframeTrack(\.self) {
                    MoveKeyframe(0)
                    CubicKeyframe(1, duration: 0.6)
                }
            }
            .frame(width: size, height: size)
            .allowsHitTesting(false)
    }

    nonisolated private func canvas(_ p: Double) -> some View {
        let fade = max(0, 1 - p)
        return ZStack {
            Circle()
                .strokeBorder(color.opacity(0.7 * fade), lineWidth: max(0.5, 3 * fade))
                .frame(width: size * (0.6 + 1.3 * p), height: size * (0.6 + 1.3 * p))
            ForEach(0..<8, id: \.self) { i in
                let angle = Angle.degrees(Double(i) * 45 + 22.5)
                let distance = size * (0.45 + 0.75 * p)
                Circle()
                    .fill(i.isMultiple(of: 2) ? color : Color.white)
                    .frame(width: size * 0.16, height: size * 0.16)
                    .scaleEffect(fade)
                    .offset(x: cos(angle.radians) * distance, y: sin(angle.radians) * distance)
            }
            .opacity(fade)
        }
        .frame(width: size * 3, height: size * 3)
    }
}

/// A tappable heart for toolbars, Now Playing and the album page.
struct FavoriteButton: View {
    let isOn: Bool
    var size: CGFloat = 22
    var onColor: Color = Theme.amber
    var offColor: Color = .primary
    var labels = (on: "Remove from Favorites", off: "Favorite")
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            AnimatedHeart(isOn: isOn, size: size, onColor: onColor, offColor: offColor)
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(.rect)
        }
        .buttonStyle(.pressable)
        .accessibilityLabel(isOn ? labels.on : labels.off)
    }
}

/// Fades a section up into place the first time it shows. Staggered by `order`.
private struct Rise: ViewModifier {
    let order: Int
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var shown = false

    func body(content: Content) -> some View {
        content
            .opacity(shown ? 1 : 0)
            .offset(y: shown || reduceMotion ? 0 : 18)
            .onAppear {
                guard !shown else { return }
                withAnimation(.spring(response: 0.55, dampingFraction: 0.86).delay(Double(order) * 0.06)) { shown = true }
            }
    }
}

extension View {
    func rise(_ order: Int = 0) -> some View { modifier(Rise(order: order)) }
}
