import SwiftUI

/// SF Symbols shown larger than any text style. Their fixed point sizes live here, behind the design
/// layer, so views never set a fixed-size system font themselves.
public enum SymbolRole: CaseIterable, Sendable {
    /// The microphone on the Capture widget (Home Screen).
    case widgetGlyph

    public var pointSize: CGFloat {
        switch self {
        case .widgetGlyph: 48
        }
    }

    public var font: Font { .system(size: pointSize) }
}
