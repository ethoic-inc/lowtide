import Testing
@testable import LowtideKit

struct ArtPaletteTests {
    private func pixels(_ colors: [(UInt8, UInt8, UInt8)]) -> [UInt8] {
        colors.flatMap { [$0.0, $0.1, $0.2, 255] }
    }

    @Test func picksTheColorfulHueOverBlackAndWhite() throws {
        // Mostly black and white with a red patch: the red should win.
        let art = pixels(Array(repeating: (0, 0, 0), count: 40)
                         + Array(repeating: (255, 255, 255), count: 40)
                         + Array(repeating: (200, 30, 30), count: 20))
        let palette = try #require(ArtPalette.from(rgba: art))
        #expect(palette.hue < 0.05 || palette.hue > 0.95)
        #expect(palette.saturation > 0.7)
    }

    @Test func grayArtFallsBackToTheAverage() throws {
        let art = pixels(Array(repeating: (120, 120, 120), count: 50) + Array(repeating: (40, 40, 40), count: 50))
        let palette = try #require(ArtPalette.from(rgba: art))
        #expect(palette.saturation == 0)
        #expect(abs(palette.brightness - 80.0 / 255) < 0.01)
    }

    @Test func backgroundStaysDarkEnoughForWhiteText() throws {
        let neon = try #require(ArtPalette.from(rgba: pixels(Array(repeating: (40, 255, 60), count: 10))))
        #expect(neon.top.brightness <= 0.48)
        #expect(neon.top.saturation <= 0.65)
        #expect(neon.bottom.brightness == 0.1)
        #expect(ArtPalette.from(rgba: []) == nil)
    }
}
