import SwiftUI

public extension View {
    /// A `Form` in the look of the redesign: a page of rows with thin lines between them, as wide as a Note (`.in`).
    /// The iPhone keeps the system's grouped form.
    /// - Parameter isPanel: for a form in a sheet or a panel, with less room around it.
    @ViewBuilder
    func pageForm(isPanel: Bool = false) -> some View {
        #if os(macOS)
        formStyle(PageFormStyle(isPanel: isPanel))
        #else
        formStyle(.grouped)
        #endif
    }
}

#if os(macOS)
/// Draws the sections of a `Form` one below the other. Labels are on the left, what they set is on the right.
public struct PageFormStyle: FormStyle {
    private let isPanel: Bool

    public init(isPanel: Bool = false) { self.isPanel = isPanel }

    public func makeBody(configuration: Configuration) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 28) {
                Group(sections: configuration.content) { sections in
                    ForEach(sections) { PageFormSection(section: $0) }
                }
            }
            .frame(maxWidth: NoteStyle.textWidth - 72, alignment: .leading)
            .padding(.horizontal, isPanel ? 20 : 36)
            .padding(.vertical, isPanel ? 18 : 30)
            .frame(maxWidth: .infinity)
        }
        .labeledContentStyle(PageLabeledContentStyle())
        .toggleStyle(PageToggleStyle())
        .textFieldStyle(PageTextFieldStyle())
        .buttonStyle(AppButtonStyle(isQuiet: true))
        .controlSize(.regular)
        .font(TextRole.body.font)
        .background(ColorRole.background.color)
    }
}

private struct PageFormSection: View {
    let section: SectionConfiguration

    var body: some View {
        if !section.header.isEmpty || !section.content.isEmpty {
            VStack(alignment: .leading, spacing: 0) {
                section.header
                    .font(TextRole.subheadline.font)
                    .fontWeight(.semibold)
                    .foregroundStyle(ColorRole.textSecondary.color)
                    .padding(.bottom, Spacing.small)
                    .accessibilityAddTraits(.isHeader)
                ForEach(section.content) { row in
                    row
                        .frame(maxWidth: .infinity, minHeight: 28, alignment: .leading)
                        .padding(.vertical, Spacing.small)
                        .edgeLine(.top)
                }
                section.footer
                    .font(TextRole.callout.font)
                    .foregroundStyle(ColorRole.textSecondary.color)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, Spacing.medium)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .edgeLine(.top)
            }
        }
    }
}

/// A label with its second line below it, as `LabeledContent` and `Toggle` take several texts.
private struct PageLabel<Label: View>: View {
    @ViewBuilder let label: Label

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.tiny) {
            Group(subviews: label) { parts in
                parts.first
                ForEach(parts.dropFirst()) { part in
                    part
                        .font(TextRole.callout.font)
                        .foregroundStyle(ColorRole.textSecondary.color)
                }
            }
        }
        .fixedSize(horizontal: false, vertical: true)
    }
}

/// The label on the left and the value on the right.
public struct PageLabeledContentStyle: LabeledContentStyle {
    public init() {}

    public func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: Spacing.xLarge) {
            PageLabel { configuration.label }
            Spacer(minLength: 0)
            configuration.content.foregroundStyle(ColorRole.textSecondary.color)
        }
    }
}

/// A small switch in the accent color at the end of its row.
public struct PageToggleStyle: ToggleStyle {
    private let spacing: CGFloat

    /// - Parameter spacing: the least room between the label and the switch.
    public init(spacing: CGFloat = Spacing.xLarge) { self.spacing = spacing }

    public func makeBody(configuration: Configuration) -> some View {
        SwitchRow(configuration: configuration, spacing: spacing)
    }

    private struct SwitchRow: View {
        let configuration: ToggleStyleConfiguration
        let spacing: CGFloat
        @Environment(\.isEnabled) private var isEnabled

        var body: some View {
            Button { configuration.isOn.toggle() } label: {
                HStack(spacing: 0) {
                    PageLabel { configuration.label }
                    Spacer(minLength: spacing)
                    knob
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .opacity(isEnabled ? 1 : 0.5)
            .accessibilityRepresentation { Toggle(isOn: configuration.$isOn) { configuration.label } }
        }

        private var knob: some View {
            Capsule()
                .fill((configuration.isOn ? ColorRole.accent : .trackerHighlight).color)
                .frame(width: 30, height: 18)
                .overlay(alignment: configuration.isOn ? .trailing : .leading) {
                    Circle()
                        .fill((configuration.isOn ? ColorRole.onAccent : .textSecondary).color)
                        .padding(3)
                }
        }
    }
}

/// Text in a thin frame, as the buttons beside it.
public struct PageTextFieldStyle: TextFieldStyle {
    public init() {}

    // The name is the protocol's.
    // swiftlint:disable:next identifier_name
    public func _body(configuration: TextField<Self._Label>) -> some View {
        configuration
            .textFieldStyle(.plain)
            .padding(.horizontal, Spacing.medium)
            .frame(height: 28)
            .overlay { RoundedRectangle(cornerRadius: 6).strokeBorder(ColorRole.separator.color) }
    }
}
#endif
