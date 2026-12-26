import SwiftUI

/// How a text role is set: a Dynamic Type text style on the system font, an optional weight and a design.
/// Plain data, so the type scale can be tested without rendering.
///
/// The iPhone follows Dynamic Type. The Mac has none, and its text styles are smaller than the redesign prototype's
/// type, so there each style has the size of the prototype (`MacType`).
public struct FontSpec: Hashable, Sendable {
    public var textStyle: Font.TextStyle
    public var weight: Font.Weight?
    public var design: Font.Design
    /// A size of its own on the Mac, in points; nil takes the one of the text style.
    public var macSize: CGFloat?

    public init(
        textStyle: Font.TextStyle, weight: Font.Weight? = nil, design: Font.Design = .default, macSize: CGFloat? = nil
    ) {
        self.textStyle = textStyle
        self.weight = weight
        self.design = design
        self.macSize = macSize
    }

    public var font: Font {
        #if os(macOS)
        Font(MacType.font(size: macSize ?? MacType.size(of: textStyle), weight: weight, design: design))
        #else
        .system(textStyle, design: design, weight: weight)
        #endif
    }
}

/// The type scale: the system font with the text styles of `FontSpec`, plus monospace for
/// Task keys and code. Views use `role.font`.
public enum TextRole: CaseIterable, Sendable {
    case largeTitle, title, title2, title3, headline, body, callout, subheadline, footnote, caption, caption2
    /// A Task or Project key such as ORG-12 (prototype `.key`: semibold monospace).
    case taskKey
    /// Markdown code blocks and the Note editor.
    case code

    public var spec: FontSpec {
        switch self {
        case .largeTitle: FontSpec(textStyle: .largeTitle)
        case .title: FontSpec(textStyle: .title)
        case .title2: FontSpec(textStyle: .title2)
        case .title3: FontSpec(textStyle: .title3)
        case .headline: FontSpec(textStyle: .headline)
        case .body: FontSpec(textStyle: .body)
        case .callout: FontSpec(textStyle: .callout)
        case .subheadline: FontSpec(textStyle: .subheadline)
        case .footnote: FontSpec(textStyle: .footnote)
        case .caption: FontSpec(textStyle: .caption)
        case .caption2: FontSpec(textStyle: .caption2)
        case .taskKey: FontSpec(textStyle: .caption, weight: .semibold, design: .monospaced)
        case .code: FontSpec(textStyle: .body, design: .monospaced)
        }
    }

    public var font: Font { spec.font }
}
