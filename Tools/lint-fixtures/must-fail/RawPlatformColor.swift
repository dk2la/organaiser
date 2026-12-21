// A view outside the design layer that builds a UIKit or AppKit color itself.
import SwiftUI

enum RawPlatformColor {
    static let gray = UIColor(white: 0.5, alpha: 1) // lint-expect: no_raw_color
    static let named = UIColor(named: "Brand") // lint-expect: no_raw_color
    static let mac = NSColor(red: 1, green: 0, blue: 0, alpha: 1) // lint-expect: no_raw_color
    static let macInit = NSColor.init(white: 1, alpha: 1) // lint-expect: no_raw_color
    static let qualified = UIKit.UIColor(white: 0, alpha: 1) // lint-expect: no_raw_color
}
