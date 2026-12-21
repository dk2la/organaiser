import SwiftUI

/// How a label and value row looks. Mac (prototype `.fld`): a fixed label column with secondary labels.
/// iPhone (`.grp .r`): the label leading, the value trailing in secondary, 44 pt rows. Plain data.
public struct FieldRowStyle: Hashable, Sendable {
    /// The label column's width; nil puts the value on the trailing edge instead.
    public var labelWidth: CGFloat?
    public var labelColor: ColorRole
    public var valueColor: ColorRole
    public var hintColor: ColorRole
    public var hintFont: FontSpec
    public var minHeight: CGFloat?

    public static func `for`(_ platform: DesignPlatform) -> FieldRowStyle {
        switch platform {
        case .mac:
            FieldRowStyle(
                labelWidth: 100, labelColor: .textSecondary, valueColor: .text,
                hintColor: .textSecondary, hintFont: TextRole.caption.spec, minHeight: nil
            )
        case .iPhone:
            FieldRowStyle(
                labelWidth: nil, labelColor: .text, valueColor: .textSecondary,
                hintColor: .textSecondary, hintFont: TextRole.footnote.spec, minHeight: 44
            )
        }
    }
}

/// A label and its value (a control or text), with an optional hint under the value.
public struct FieldRow<Value: View>: View {
    private let label: String
    private let hint: String?
    private let value: Value
    private let style = FieldRowStyle.for(.current)

    public init(_ label: String, hint: String? = nil, @ViewBuilder value: () -> Value) {
        self.label = label
        self.hint = hint
        self.value = value()
    }

    public var body: some View {
        if let labelWidth = style.labelWidth {
            HStack(alignment: .firstTextBaseline, spacing: Spacing.small) {
                Text(label)
                    .foregroundStyle(style.labelColor.color)
                    .frame(width: labelWidth, alignment: .leading)
                VStack(alignment: .leading, spacing: Spacing.tiny) {
                    value.foregroundStyle(style.valueColor.color)
                    hintText
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        } else {
            VStack(alignment: .leading, spacing: Spacing.tiny) {
                HStack(spacing: Spacing.medium) {
                    Text(label).foregroundStyle(style.labelColor.color)
                    Spacer(minLength: Spacing.medium)
                    value.foregroundStyle(style.valueColor.color)
                }
                hintText
            }
            .frame(minHeight: style.minHeight)
        }
    }

    @ViewBuilder private var hintText: some View {
        if let hint {
            Text(hint)
                .font(style.hintFont.font)
                .foregroundStyle(style.hintColor.color)
        }
    }
}
