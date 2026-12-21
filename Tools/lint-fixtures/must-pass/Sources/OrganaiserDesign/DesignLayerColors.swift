// The same raw code as the must-fail fixtures, at a path shaped like the design
// target (Packages/OrganaiserKit/Sources/OrganaiserDesign/), where it is allowed.
import SwiftUI

enum DesignLayerColors {
    static func calendar(_ value: CGColor) -> Color {
        Color(value)
    }

    static let link = Color(red: 0.2, green: 0.6, blue: 1)
    static let platform = UIColor(white: 0.5, alpha: 1)
    static let mac = NSColor(red: 1, green: 0, blue: 0, alpha: 1)
    static let symbol = Font.system(size: 48)
    static let caption = Font.system(size: 12, weight: .semibold)
}
