import LowtideKit
import SwiftUI
import UIKit

extension ArtPalette {
    /// Reads the art's color from a 24 × 24 thumbnail of the image.
    init?(image: UIImage) {
        guard let cg = image.cgImage else { return nil }
        let side = 24
        var bytes = [UInt8](repeating: 0, count: side * side * 4)
        let drawn = bytes.withUnsafeMutableBytes { buffer -> Bool in
            guard let context = CGContext(data: buffer.baseAddress, width: side, height: side,
                                          bitsPerComponent: 8, bytesPerRow: side * 4,
                                          space: CGColorSpaceCreateDeviceRGB(),
                                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
            else { return false }
            context.interpolationQuality = .medium
            context.draw(cg, in: CGRect(x: 0, y: 0, width: side, height: side))
            return true
        }
        guard drawn, let palette = ArtPalette.from(rgba: bytes) else { return nil }
        self = palette
    }

    var color: Color { Color(hue: hue, saturation: saturation, brightness: brightness) }
}

/// Now Playing's backdrop: a gradient in the cover's own color, with the
/// blurred cover over it, cross-fading when the song changes. Falls back to
/// Lowtide's night teal until the art loads.
struct ArtBackground: View {
    @Environment(AppModel.self) private var model
    let coverArt: String?
    @State private var palette: ArtPalette?

    var body: some View {
        ZStack {
            Theme.nightGradient
            if let palette {
                LinearGradient(colors: [palette.top.color, palette.bottom.color], startPoint: .top, endPoint: .bottom)
                    .id(palette)
                    .transition(.opacity)
            }
            CoverArt(id: coverArt, size: 900, cornerRadius: 0)
                .scaledToFill()
                .blur(radius: 90)
                .opacity(0.25)
            // Keeps the controls readable on light artwork.
            LinearGradient(colors: [.clear, Theme.night.opacity(0.55)], startPoint: .center, endPoint: .bottom)
        }
        .animation(.easeInOut(duration: 0.6), value: palette)
        .task(id: coverArt) {
            guard let image = await model.artwork.image(coverArt, size: 900) else {
                palette = nil
                return
            }
            palette = ArtPalette(image: image)
        }
    }
}
