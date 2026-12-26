import SwiftUI

/// How a section header looks: quiet and as written on the Mac (`.head` of the redesign prototype), uppercase on the
/// iPhone as in the system's lists.
/// Plain data, testable without rendering.
public struct SectionHeaderStyle: Hashable, Sendable {
    public var font: FontSpec
    public var color: ColorRole
    public var isUppercase: Bool

    public static func `for`(_ platform: DesignPlatform) -> SectionHeaderStyle {
        switch platform {
        case .mac:
            SectionHeaderStyle(
                font: FontSpec(textStyle: .callout, weight: .semibold), color: .textSecondary, isUppercase: false)
        case .iPhone:
            SectionHeaderStyle(font: FontSpec(textStyle: .footnote), color: .textSecondary, isUppercase: true)
        }
    }

    /// The header text as shown.
    public func text(_ title: String) -> String { isUppercase ? title.uppercased() : title }
}

/// A section header, e.g. "CHECKLIST ITEMS", with optional trailing text such as a "2/3" count.
public struct SectionHeader: View {
    private let title: String
    private let trailing: String?
    private let style = SectionHeaderStyle.for(.current)

    public init(_ title: String, trailing: String? = nil) {
        self.title = title
        self.trailing = trailing
    }

    public var body: some View {
        HStack {
            Text(style.text(title))
                .tracking(style.isUppercase ? 0.4 : 0)
                .accessibilityAddTraits(.isHeader)
            Spacer(minLength: Spacing.medium)
            if let trailing {
                Text(trailing).monospacedDigit()
            }
        }
        .font(style.font.font)
        .foregroundStyle(style.color.color)
    }
}
