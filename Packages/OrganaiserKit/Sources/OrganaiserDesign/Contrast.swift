import Foundation

public extension ColorValue {
    /// The WCAG 2 relative luminance of the color's sRGB components (opacity ignored), 0...1.
    var relativeLuminance: Double {
        func linear(_ component: Double) -> Double {
            component <= 0.04045 ? component / 12.92 : pow((component + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * linear(red) + 0.7152 * linear(green) + 0.0722 * linear(blue)
    }

    /// The WCAG 2 contrast ratio between two opaque colors, 1...21. Composite translucent colors over
    /// what is behind them first.
    func contrastRatio(with other: ColorValue) -> Double {
        let lighter = max(relativeLuminance, other.relativeLuminance)
        let darker = min(relativeLuminance, other.relativeLuminance)
        return (lighter + 0.05) / (darker + 0.05)
    }

    /// The opaque color seen when this color is drawn over `background` (source-over in sRGB, as CSS
    /// `color-mix(in srgb, …)` mixes).
    func composited(over background: ColorValue) -> ColorValue {
        let behind = background.opacity
        let alpha = opacity + behind * (1 - opacity)
        guard alpha > 0 else { return ColorValue(red: 0, green: 0, blue: 0, opacity: 0) }
        func mix(_ top: Double, _ bottom: Double) -> Double {
            (top * opacity + bottom * behind * (1 - opacity)) / alpha
        }
        return ColorValue(
            red: mix(red, background.red),
            green: mix(green, background.green),
            blue: mix(blue, background.blue),
            opacity: alpha
        )
    }
}
