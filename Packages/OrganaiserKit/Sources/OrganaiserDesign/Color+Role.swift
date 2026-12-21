import SwiftUI
#if canImport(AppKit)
import AppKit
#elseif canImport(UIKit)
import UIKit
#endif

public extension ColorRole {
    /// The role as one SwiftUI color that follows the system appearance: its light value in light mode,
    /// its dark value in dark mode, from the palette of the platform this runs on.
    var color: Color {
        let colors = ColorPalette.current[self] ?? Self.missing
        #if canImport(AppKit)
        return Color(nsColor: NSColor(name: nil) { appearance in
            let isDark = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
            return NSColor(colors.value(in: isDark ? .dark : .light))
        })
        #else
        return Color(uiColor: UIColor { traits in
            UIColor(colors.value(in: traits.userInterfaceStyle == .dark ? .dark : .light))
        })
        #endif
    }

    /// Never used: `ColorPaletteTests` checks that every role has a value.
    private static let missing = AppearanceColors(
        light: ColorValue(red: 1, green: 0, blue: 1, opacity: 1),
        dark: ColorValue(red: 1, green: 0, blue: 1, opacity: 1)
    )
}

#if canImport(AppKit)
private extension NSColor {
    convenience init(_ value: ColorValue) {
        self.init(srgbRed: value.red, green: value.green, blue: value.blue, alpha: value.opacity)
    }
}
#else
private extension UIColor {
    convenience init(_ value: ColorValue) {
        self.init(red: value.red, green: value.green, blue: value.blue, alpha: value.opacity)
    }
}
#endif
