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

/// The colors a cover gives the screen behind it.
struct ArtworkPalette: Hashable, Sendable {
    /// One to six colors, the strongest first. All are dark enough for white text.
    var colors: [RGBColor]

    var background: RGBColor { colors[0] }

    /// Used when there is no cover.
    static let fallback = ArtworkPalette(colors: [
        RGBColor(red: 0.24, green: 0.16, blue: 0.42),
        RGBColor(red: 0.03, green: 0.26, blue: 0.33),
        RGBColor(red: 0.40, green: 0.16, blue: 0.24),
    ])

    /// Colors for a 3 by 3 mesh, row by row. Lower rows are darker, because the controls sit there.
    var meshColors: [RGBColor] {
        let layout: [(color: Int, brightness: Double)] = [
            (0, 0.90), (1, 0.95), (2, 0.80),
            (3, 0.85), (0, 1.00), (1, 0.70),
            (4, 0.50), (5, 0.60), (0, 0.45),
        ]
        return layout.map { colors[$0.color % colors.count].scaled(by: $0.brightness) }
    }

    /// Finds the main colors in 8-bit RGBA pixels.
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
        let ranked = groups.sorted { $0.weight > $1.weight }
        let chosen = if isColorful, let strongest = ranked.first {
            // Hues that only show up in a few pixels would look out of place this large.
            ranked.prefix(6).filter { $0.weight > strongest.weight * 0.08 }
        } else {
            [everything]
        }
        colors = chosen.map { group in
            RGBColor(
                red: group.red / group.weight,
                green: group.green / group.weight,
                blue: group.blue / group.weight
            )
            .darkenedForWhiteText()
        }
    }

    private init(colors: [RGBColor]) {
        self.colors = colors.map { $0.darkenedForWhiteText() }
    }
}
