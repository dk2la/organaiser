import SwiftUI
#if canImport(AppKit)
import AppKit
typealias PlatformFont = NSFont
typealias PlatformColor = NSColor
#else
import UIKit
typealias PlatformFont = UIFont
typealias PlatformColor = UIColor
#endif

/// Sets the first line of a Note as its title and the rest as text, while the user types.
@MainActor
final class NoteTextStyling: NSObject, @preconcurrency NSTextStorageDelegate {
    private let style = NoteStyle.for(.current)

    var title: [NSAttributedString.Key: Any] {
        attributes(style.titleFont, lineSpacing: 0, after: NoteStyle.titleSpacing)
    }
    var body: [NSAttributedString.Key: Any] {
        attributes(style.bodyFont, lineSpacing: MarkdownStyle.lineSpacing, after: 0)
    }

    private func attributes(
        _ font: FontSpec, lineSpacing: CGFloat, after: CGFloat
    ) -> [NSAttributedString.Key: Any] {
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineSpacing = lineSpacing
        paragraph.paragraphSpacing = after
        return [
            .font: font.platformFont, .foregroundColor: PlatformColor(ColorRole.text.color), .paragraphStyle: paragraph
        ]
    }

    /// How the next character at `location` is set.
    func typing(at location: Int, in text: String) -> [NSAttributedString.Key: Any] {
        let text = text as NSString
        var end = 0
        text.getParagraphStart(nil, end: nil, contentsEnd: &end, for: NSRange(location: 0, length: 0))
        return location <= end ? title : body
    }

    /// Only the lines that changed are set again. The one after them may just have become, or stopped being, a part
    /// of the first one.
    #if canImport(AppKit)
    func textStorage(
        _ storage: NSTextStorage, willProcessEditing mask: NSTextStorageEditActions, range: NSRange,
        changeInLength delta: Int
    ) {
        if mask.contains(.editedCharacters) { restyle(storage, around: range) }
    }
    #else
    func textStorage(
        _ storage: NSTextStorage, willProcessEditing mask: NSTextStorage.EditActions, range: NSRange,
        changeInLength delta: Int
    ) {
        if mask.contains(.editedCharacters) { restyle(storage, around: range) }
    }
    #endif

    private func restyle(_ storage: NSTextStorage, around range: NSRange) {
        let text = storage.string as NSString
        guard text.length > 0 else { return }
        let end = min(NSMaxRange(range) + 1, text.length)
        let changed = text.paragraphRange(for: NSRange(location: range.location, length: end - range.location))
        let first = text.paragraphRange(for: NSRange(location: 0, length: 0))
        // Added, not set: a word that is still being composed keeps its underline.
        storage.addAttributes(body, range: changed)
        if changed.location < NSMaxRange(first) { storage.addAttributes(title, range: first) }
    }
}

extension FontSpec {
    /// The same font for AppKit and UIKit text; it follows Dynamic Type too.
    @MainActor var platformFont: PlatformFont {
        #if canImport(AppKit)
        return MacType.font(size: macSize ?? MacType.size(of: textStyle), weight: weight, design: design)
        #else
        let font = PlatformFont.preferredFont(forTextStyle: platformTextStyle)
        guard let weight else { return font }
        let descriptor = font.fontDescriptor.addingAttributes(
            [.traits: [UIFontDescriptor.TraitKey.weight: weight.platformWeight]])
        return UIFont(descriptor: descriptor, size: 0)
        #endif
    }

    #if canImport(UIKit)
    private var platformTextStyle: PlatformFont.TextStyle {
        switch textStyle {
        case .largeTitle: .largeTitle
        case .title: .title1
        case .title2: .title2
        case .title3: .title3
        case .headline: .headline
        case .subheadline: .subheadline
        case .callout: .callout
        case .footnote: .footnote
        case .caption: .caption1
        case .caption2: .caption2
        default: .body
        }
    }
    #endif
}

#if canImport(UIKit)
private extension Font.Weight {
    var platformWeight: PlatformFont.Weight {
        switch self {
        case .medium: .medium
        case .semibold: .semibold
        case .bold: .bold
        default: .regular
        }
    }
}
#endif
