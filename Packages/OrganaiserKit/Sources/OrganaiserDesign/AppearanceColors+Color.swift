import SwiftUI
#if canImport(AppKit)
import AppKit
#elseif canImport(UIKit)
import UIKit
#endif

public extension AppearanceColors {
    /// The pair as one SwiftUI color that follows the system appearance, for derived colors that are not
    /// a `ColorRole` (such as an Event's fill from its calendar color).
    var color: Color {
        let light = light
        let dark = dark
        #if canImport(AppKit)
        return Color(nsColor: NSColor(name: nil) { appearance in
            let value = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? dark : light
            return NSColor(srgbRed: value.red, green: value.green, blue: value.blue, alpha: value.opacity)
        })
        #else
        return Color(uiColor: UIColor { traits in
            let value = traits.userInterfaceStyle == .dark ? dark : light
            return UIColor(red: value.red, green: value.green, blue: value.blue, alpha: value.opacity)
        })
        #endif
    }
}
