import OrganaiserCore
import OrganaiserDesign
import SwiftUI

/// Every shortcut of the app in groups, from `AppAction`, the one list of shortcuts.
struct ShortcutSheet: View {
    @Environment(\.dismiss) private var dismiss

    private static let left: [ActionGroup] = [.task, .connections, .order, .select, .highlight, .newTaskDialog]
    private static var right: [ActionGroup] { ActionGroup.allCases.filter { !left.contains($0) } }
    private static var exampleWhileTyping: String? { NewTaskModel.readableKeys(of: .status, isEditingText: true) }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text(AppAction.showShortcuts.title)
                    .font(TextRole.title2.font.weight(.semibold))
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                Button("Done") { dismiss() }
                    .keyboardShortcut(.defaultAction)
            }
            .padding(Spacing.xxLarge)
            Divider()
            ScrollView {
                HStack(alignment: .top, spacing: 2 * Spacing.xxLarge) {
                    column(Self.left)
                    column(Self.right)
                }
                .padding(Spacing.xxLarge)
            }
        }
        .frame(width: 760, height: 620)
        .background(ColorRole.sheet.color)
        .onExitCommand { dismiss() }
    }

    private func column(_ groups: [ActionGroup]) -> some View {
        VStack(alignment: .leading, spacing: Spacing.xxLarge) {
            ForEach(groups, id: \.self) { group in
                VStack(alignment: .leading, spacing: Spacing.medium) {
                    Text(group.title)
                        .font(TextRole.body.font.weight(.semibold))
                        .accessibilityAddTraits(.isHeader)
                    ForEach(group.actionsWithKeys, id: \.self) { row($0) }
                    if group == .newTaskDialog, let keys = Self.exampleWhileTyping {
                        Text("""
                            While you type, the keys that set a property need Control: \(keys) for the Status. \
                            ⌃A, ⌃D and ⌃P edit the text, as everywhere on the Mac.
                            """)
                            .font(TextRole.callout.font)
                            .foregroundStyle(ColorRole.trackerTextSecondary.color)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
    }

    private func row(_ action: AppAction) -> some View {
        HStack(spacing: Spacing.small) {
            Text(action.name).foregroundStyle(ColorRole.text.color)
            Spacer(minLength: Spacing.medium)
            ForEach(action.readableKeys, id: \.self) { keys in
                Text(keys)
                    .font(TextRole.callout.font)
                    .foregroundStyle(ColorRole.trackerTextSecondary.color)
                    .padding(.horizontal, Spacing.small)
                    .padding(.vertical, Spacing.tiny)
                    .background(ColorRole.trackerHighlight.color, in: RoundedRectangle(cornerRadius: Radius.small))
            }
        }
        .font(TextRole.body.font)
        .lineLimit(1)
        .accessibilityElement(children: .combine)
    }
}
