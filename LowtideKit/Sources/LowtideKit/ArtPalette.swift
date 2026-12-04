import Foundation

/// The color Now Playing takes from album art: the most prominent colorful
/// hue, or the plain average for gray or black-and-white covers. Works on raw
/// RGBA bytes so it stays free of UIKit and testable.
public struct ArtPalette: Sendable, Hashable {
    /// 0...1 each.
    public var hue: Double
    public var saturation: Double
    public var brightness: Double

    public init(hue: Double, saturation: Double, brightness: Double) {
        self.hue = hue
        self.saturation = saturation
        self.brightness = brightness
    }

    /// Picks the art's color from tightly packed 8-bit RGBA pixels (a small
    /// thumbnail is plenty: 24 × 24 is what the app sends).
    public static func from(rgba bytes: [UInt8]) -> ArtPalette? {
        let count = bytes.count / 4
        guard count > 0 else { return nil }

        let binCount = 12
        var weight = [Double](repeating: 0, count: binCount)
        var sums = [(r: Double, g: Double, b: Double)](repeating: (0, 0, 0), count: binCount)
        var total = (r: 0.0, g: 0.0, b: 0.0)

        for i in 0..<count {
            let r = Double(bytes[i * 4]) / 255
            let g = Double(bytes[i * 4 + 1]) / 255
            let b = Double(bytes[i * 4 + 2]) / 255
            total.r += r; total.g += g; total.b += b
            let (h, s, v) = hsb(r, g, b)
            // Near-black, near-white and gray pixels say little about the art's color.
            guard s > 0.2, v > 0.15, v < 0.98 else { continue }
            let bin = min(Int(h * Double(binCount)), binCount - 1)
            let w = s * v
            weight[bin] += w
            sums[bin].r += r * w; sums[bin].g += g * w; sums[bin].b += b * w
        }

        let best = weight.indices.max { weight[$0] < weight[$1] }!
        // Colorful pixels must cover a real share of the cover, or it reads as gray.
        if weight[best] > Double(count) * 0.04 {
            let w = weight[best]
            let (h, s, v) = hsb(sums[best].r / w, sums[best].g / w, sums[best].b / w)
            return ArtPalette(hue: h, saturation: s, brightness: v)
        }
        let n = Double(count)
        let (h, s, v) = hsb(total.r / n, total.g / n, total.b / n)
        return ArtPalette(hue: h, saturation: s, brightness: v)
    }

    /// The top of the background: the art's hue, deep enough that white text
    /// stays readable and never neon.
    public var top: ArtPalette {
        ArtPalette(hue: hue, saturation: min(saturation, 0.65), brightness: min(max(brightness, 0.32), 0.48))
    }

    /// The bottom of the background: nearly night, with a trace of the hue.
    public var bottom: ArtPalette {
        ArtPalette(hue: hue, saturation: min(saturation, 0.55), brightness: 0.1)
    }

    static func hsb(_ r: Double, _ g: Double, _ b: Double) -> (Double, Double, Double) {
        let maxC = max(r, g, b), minC = min(r, g, b), delta = maxC - minC
        let s = maxC == 0 ? 0 : delta / maxC
        guard delta > 0 else { return (0, s, maxC) }
        var h: Double
        if maxC == r { h = (g - b) / delta } else if maxC == g { h = 2 + (b - r) / delta } else { h = 4 + (r - g) / delta }
        h /= 6
        if h < 0 { h += 1 }
        return (h, s, maxC)
    }
}
