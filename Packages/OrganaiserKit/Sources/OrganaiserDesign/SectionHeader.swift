import SwiftUI

/// How a section header looks (prototype `.sec` on Mac, `.gh` on iPhone): uppercase secondary text.
/// Plain data, testable without rendering.
public struct SectionHeaderStyle: Hashable, Sendable {
    public var font: FontSpec
    public var color: ColorRole

    public static func `for`(_ platform: DesignPlatform) -> SectionHeaderStyle {
        switch platform {
        case .mac: SectionHeaderStyle(font: FontSpec(textStyle: .caption, weight: .semibold), color: .textSecondary)
        case .iPhone: SectionHeaderStyle(font: FontSpec(textStyle: .footnote), color: .textSecondary)
        }
    }

    /// The header text as shown.
    public func text(_ title: String) -> String { title.uppercased() }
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
                .tracking(0.4)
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
