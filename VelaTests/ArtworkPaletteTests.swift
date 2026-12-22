import Foundation
import Testing
@testable import Vela

struct ArtworkPaletteTests {
    private func pixels(_ colors: [(UInt8, UInt8, UInt8)], alpha: UInt8 = 255) -> [UInt8] {
        colors.flatMap { [$0.0, $0.1, $0.2, alpha] }
    }

    private func repeated(_ color: (UInt8, UInt8, UInt8), _ count: Int) -> [(UInt8, UInt8, UInt8)] {
        Array(repeating: color, count: count)
    }

    @Test func aStrongColorBeatsAWhiteBackground() throws {
        let cover = pixels(repeated((255, 255, 255), 80) + repeated((220, 30, 40), 20))
        let color = try #require(ArtworkPalette(rgbaPixels: cover)).background
        #expect(color.red > color.green * 3)
        #expect(color.red > color.blue * 3)
    }

    @Test func theMostCommonHueWins() throws {
        let cover = pixels(repeated((20, 60, 200), 60) + repeated((200, 160, 20), 40))
        let color = try #require(ArtworkPalette(rgbaPixels: cover)).background
        #expect(color.blue > color.red)
    }

    @Test func aBlackAndWhiteCoverStaysGray() throws {
        let cover = pixels(repeated((230, 229, 231), 50) + repeated((20, 21, 20), 50))
        let color = try #require(ArtworkPalette(rgbaPixels: cover)).background
        #expect(abs(color.red - color.blue) < 0.02)
        #expect(abs(color.red - color.green) < 0.02)
    }

    @Test(arguments: [(255, 255, 255), (255, 240, 0), (0, 255, 255), (255, 120, 180), (0, 0, 0)] as [(UInt8, UInt8, UInt8)])
    func whiteTextIsAlwaysReadable(red: UInt8, green: UInt8, blue: UInt8) throws {
        let palette = try #require(ArtworkPalette(rgbaPixels: pixels(repeated((red, green, blue), 10))))
        let contrast = 1.05 / (palette.background.luminance + 0.05)
        #expect(contrast >= 7)
    }

    @Test func emptyOrTransparentImagesHaveNoColor() {
        #expect(ArtworkPalette(rgbaPixels: []) == nil)
        #expect(ArtworkPalette(rgbaPixels: [1, 2, 3]) == nil)
        #expect(ArtworkPalette(rgbaPixels: pixels(repeated((255, 0, 0), 5), alpha: 0)) == nil)
    }
}
