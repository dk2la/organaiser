import SwiftUI

/// How a text role is set: a Dynamic Type text style on the system font, an optional weight and a design.
/// Plain data, so the type scale can be tested without rendering.
public struct FontSpec: Hashable, Sendable {
    public var textStyle: Font.TextStyle
    public var weight: Font.Weight?
    public var design: Font.Design

    public init(textStyle: Font.TextStyle, weight: Font.Weight? = nil, design: Font.Design = .default) {
        self.textStyle = textStyle
        self.weight = weight
        self.design = design
    }

    /// The font: the system font at the text style's size, so it follows Dynamic Type.
    public var font: Font {
        .system(textStyle, design: design, weight: weight)
    }
}

/// The type scale (ADR 0004): the system font with Dynamic Type text styles, plus monospace for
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
