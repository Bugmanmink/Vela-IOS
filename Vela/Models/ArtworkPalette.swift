import Foundation

/// An sRGB color with components from 0 to 1.
struct RGBColor: Hashable, Sendable {
    var red: Double
    var green: Double
    var blue: Double

    /// How bright the color looks, from 0 to 1, as WCAG defines it.
    var luminance: Double {
        func linear(_ value: Double) -> Double {
            value <= 0.04045 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * linear(red) + 0.7152 * linear(green) + 0.0722 * linear(blue)
    }

    func scaled(by factor: Double) -> RGBColor {
        RGBColor(red: red * factor, green: green * factor, blue: blue * factor)
    }

    /// Darkens the color until white text on it has a contrast of at least 7 to 1.
    func darkenedForWhiteText() -> RGBColor {
        let maximumLuminance = 0.10
        var color = self
        while color.luminance > maximumLuminance { color = color.scaled(by: 0.94) }
        return color
    }
}

/// The color a cover gives the screen behind it.
struct ArtworkPalette: Hashable, Sendable {
    /// Dark enough for white text.
    var background: RGBColor

    /// Used when there is no cover.
    static let fallback = ArtworkPalette(background: RGBColor(red: 0.16, green: 0.14, blue: 0.26))

    /// Finds the main color in 8-bit RGBA pixels.
    ///
    /// Pixels are grouped by hue and colorful ones count for more, so a cover with a strong color
    /// on a black or white background gives that color and not gray.
    init?(rgbaPixels pixels: [UInt8]) {
        struct Group {
            var red = 0.0, green = 0.0, blue = 0.0, weight = 0.0
        }
        var groups = [Group](repeating: Group(), count: 12)
        var everything = Group()
        var colorfulness = 0.0

        for start in stride(from: 0, to: pixels.count - pixels.count % 4, by: 4) {
            let alpha = Double(pixels[start + 3]) / 255
            guard alpha > 0.5 else { continue }
            let red = Double(pixels[start]) / 255
            let green = Double(pixels[start + 1]) / 255
            let blue = Double(pixels[start + 2]) / 255
            everything.red += red
            everything.green += green
            everything.blue += blue
            everything.weight += 1

            let highest = max(red, green, blue)
            let chroma = highest - min(red, green, blue)
            guard chroma > 0.08 else { continue }
            let hue: Double = if highest == red {
                ((green - blue) / chroma + 6).truncatingRemainder(dividingBy: 6)
            } else if highest == green {
                (blue - red) / chroma + 2
            } else {
                (red - green) / chroma + 4
            }
            let index = Int(hue * 2) % groups.count
            groups[index].red += red * chroma
            groups[index].green += green * chroma
            groups[index].blue += blue * chroma
            groups[index].weight += chroma
            colorfulness += chroma
        }

        guard everything.weight > 0 else { return nil }
        // Below this, the cover is close enough to black and white that a hue would look wrong.
        let isColorful = colorfulness / everything.weight > 0.03
        let strongest = groups.max { $0.weight < $1.weight } ?? everything
        let chosen = isColorful ? strongest : everything
        let average = RGBColor(
            red: chosen.red / chosen.weight,
            green: chosen.green / chosen.weight,
            blue: chosen.blue / chosen.weight
        )
        background = average.darkenedForWhiteText()
    }

    init(background: RGBColor) {
        self.background = background
    }
}
