import OrganaiserDesign
import SwiftUI
import Testing

/// The type scale: the system font on Dynamic Type text styles, plus monospace for Task keys and code.
struct TypographyTests {
    @Test func aTaskKeyIsSemiboldMonospaceAtCaptionSize() {
        // Prototype `.key`: 600 11px ui-monospace.
        #expect(TextRole.taskKey.spec == FontSpec(textStyle: .caption, weight: .semibold, design: .monospaced))
    }

    @Test func onlyTaskKeysAndCodeAreMonospaced() {
        let monospaced = TextRole.allCases.filter { $0.spec.design == .monospaced }

        #expect(Set(monospaced) == [.taskKey, .code])
    }

    @Test(arguments: [
        (TextRole.largeTitle, Font.TextStyle.largeTitle),
        (.title, .title), (.title2, .title2), (.title3, .title3), (.headline, .headline),
        (.body, .body), (.callout, .callout), (.subheadline, .subheadline), (.footnote, .footnote),
        (.caption, .caption), (.caption2, .caption2), (.code, .body)
    ])
    func eachRoleScalesWithItsDynamicTypeTextStyle(role: TextRole, style: Font.TextStyle) {
        #expect(role.spec.textStyle == style)
    }
}
