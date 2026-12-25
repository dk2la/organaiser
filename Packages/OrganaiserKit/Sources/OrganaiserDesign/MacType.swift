#if os(macOS)
import AppKit
import SwiftUI

/// The type of the redesign prototype on the Mac: its sizes in CSS pixels, which are points, and its weights, which
/// lie between those the system names.
enum MacType {
    static func size(of style: Font.TextStyle) -> CGFloat {
        switch style {
        case .largeTitle: 27  // `.b.title`
        case .title: 22
        case .title2: 20  // `.b.h1`
        case .title3: 17  // `.b.h2`
        case .callout, .subheadline: 12.5  // `.n p`, `.row small`
        case .footnote, .caption: 12  // `.nav small`, `kbd`
        case .caption2: 11.5  // `.hr`
        default: 14  // `body`
        }
    }

    /// The prototype's `font-weight`.
    static func cssWeight(_ weight: Font.Weight?) -> Int {
        switch weight {
        case .medium: 550
        case .semibold: 600
        case .bold: 650
        default: 400
        }
    }

    static func font(size: CGFloat, weight: Font.Weight?, design: Font.Design) -> NSFont {
        let weight = cssWeight(weight)
        if design == .monospaced {
            return .monospacedSystemFont(ofSize: size, weight: weight >= 600 ? .semibold : .regular)
        }
        return font(size: size, cssWeight: weight)
    }

    static func font(size: CGFloat, cssWeight weight: Int) -> NSFont {
        let regular = NSFont.systemFont(ofSize: size)
        guard weight != 400 else { return regular }
        let descriptor = regular.fontDescriptor.addingAttributes([.variation: [NSNumber(value: weightAxis): weight]])
        return NSFont(descriptor: descriptor, size: size) ?? .systemFont(ofSize: size, weight: .semibold)
    }

    /// `wght`, the axis of a variable font for its weight.
    private static let weightAxis = 0x7767_6874
}
#endif
