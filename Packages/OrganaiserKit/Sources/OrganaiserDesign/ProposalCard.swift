import OrganaiserCore
import SwiftUI

/// One line of a Proposal card's details, e.g. "Deadline" and "Fri, 18 Dec 2026".
public struct ProposalField: Hashable, Sendable {
    public var name: String
    public var value: String

    public init(_ name: String, _ value: String) {
        self.name = name
        self.value = value
    }
}

/// The shared Proposal card (prototype `.pcard`): the type with its tint on the left edge, the title, the
/// details, and the actions while it is pending or a badge once decided; an error line when the user's
/// last action on it failed. On the Mac the actions sit in a column on the right; on the iPhone in a row
/// under the details.
public struct ProposalCardLayout<Actions: View>: View {
    private let type: ProposalType
    private let title: String
    private let fields: [ProposalField]
    private let state: ProposalState
    private let isEdited: Bool
    private let errorMessage: String?
    private let actions: Actions

    public init(
        type: ProposalType, title: String, fields: [ProposalField], state: ProposalState, isEdited: Bool,
        errorMessage: String?, @ViewBuilder actions: () -> Actions
    ) {
        self.type = type
        self.title = title
        self.fields = fields
        self.state = state
        self.isEdited = isEdited
        self.errorMessage = errorMessage
        self.actions = actions()
    }

    private var style: ProposalCardStyle {
        ProposalCardStyle.style(state: state, hasError: errorMessage != nil)
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: Spacing.small) {
            #if os(macOS)
            HStack(alignment: .center, spacing: Spacing.large) {
                details
                Spacer(minLength: 0)
                trailing.fixedSize()
            }
            #else
            details
            trailing
            #endif
            if style.showsError, let errorMessage {
                Label(errorMessage, systemImage: "exclamationmark.triangle.fill")
                    .font(TextRole.footnote.font)
                    .foregroundStyle(ProposalCardStyle.errorText.color)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.vertical, Spacing.large - Spacing.tiny)
        .padding(.horizontal, Spacing.large)
        .padding(.leading, Spacing.tiny)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(style.background.color)
        .overlay(alignment: .leading) {
            Rectangle().fill(type.style.tint.color).frame(width: 3)
        }
        .clipShape(RoundedRectangle(cornerRadius: Radius.large, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: Radius.large, style: .continuous)
                .strokeBorder(style.border.color, lineWidth: 1)
        }
        .opacity(style.opacity)
        .accessibilityElement(children: .contain)
    }

    private var details: some View {
        VStack(alignment: .leading, spacing: Spacing.xSmall) {
            HStack(spacing: Spacing.xSmall) {
                Label(type.style.label, systemImage: type.style.symbol)
                    .font(TextRole.caption.font)
                    .padding(.horizontal, Spacing.medium)
                    .padding(.vertical, Spacing.tiny / 2)
                    .foregroundStyle(ColorRole.onChipSelected.color)
                    .background(Capsule().fill(ColorRole.chipSelected.color))
                if isEdited, state == .pending {
                    Text("Edited")
                        .font(TextRole.caption.font)
                        .padding(.horizontal, Spacing.medium)
                        .padding(.vertical, Spacing.tiny / 2)
                        .foregroundStyle(ColorRole.chipText.color)
                        .background(Capsule().fill(ColorRole.chip.color))
                }
            }
            Text(title)
                .font(TextRole.headline.font)
                .foregroundStyle(ColorRole.text.color)
                .fixedSize(horizontal: false, vertical: true)
            if !fields.isEmpty {
                fieldsText
                    .font(TextRole.footnote.font)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    /// The details as one wrapping line, "Project ORG · Deadline Fri, 18 Dec 2026".
    private var fieldsText: Text {
        fields.enumerated().reduce(Text(verbatim: "")) { text, item in
            let separator = item.offset == 0 ? Text(verbatim: "") : Text(verbatim: " · ")
            let name = Text(item.element.name).foregroundStyle(ColorRole.textSecondary.color)
            let value = Text(item.element.value).foregroundStyle(ColorRole.textLabel.color)
            return Text("\(text)\(separator)\(name) \(value)")
        }
    }

    @ViewBuilder private var trailing: some View {
        if style.showsActions {
            #if os(macOS)
            VStack(alignment: .trailing, spacing: Spacing.small) { actions }
            #else
            HStack(spacing: Spacing.medium) { actions }
            #endif
        } else if let badge = style.badge {
            let text: ColorRole = badge.isSuccess ? .pillSuccessText : .pillNeutralText
            let fill: ColorRole = badge.isSuccess ? .pillSuccessBackground : .pillNeutralBackground
            Text(badge.title)
                .font(TextRole.caption.font)
                .padding(.horizontal, Spacing.medium)
                .padding(.vertical, Spacing.tiny)
                .foregroundStyle(text.color)
                .background(Capsule().fill(fill.color))
        }
    }
}
