#if os(macOS)
import OrganaiserCore
import OrganaiserDesign
import SwiftUI

/// The title of the Task page. Return goes on to the description, Esc leaves the field; both save it.
struct TaskPageTitle: View {
    @Bindable var model: TaskPageModel
    let focus: FocusState<TaskPageField?>.Binding

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.xSmall) {
            TextField("Title", text: $model.title.text, axis: .vertical)
                .textFieldStyle(.plain)
                .font(TaskPageMetrics.titleFont.font)
                .foregroundStyle(ColorRole.text.color)
                .focused(focus, equals: .title)
                .onSubmit { focus.wrappedValue = .description }
                .leavesOnEscape(focus)
            if model.title.changedElsewhere {
                ChangedElsewhereNote { model.title.takeStored() }
            }
        }
    }
}

/// The description: rendered Markdown that turns into its source while the user is in it. The text editor is
/// always there, covered by the rendered text, which lets clicks through to it: so the editor takes the focus
/// and places the insertion point like any other field.
struct TaskPageDescription: View {
    @Bindable var model: TaskPageModel
    let focus: FocusState<TaskPageField?>.Binding

    private var isEditing: Bool { focus.wrappedValue == .description }

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.xSmall) {
            // Not a Group: that would give each branch an editor of its own.
            ZStack(alignment: .topLeading) {
                if isEditing {
                    // Laid out like the editor, which gets its height from it.
                    Text(model.description.text + " ")
                        .font(TextRole.body.font)
                        .lineSpacing(MarkdownStyle.lineSpacing)
                        .hidden()
                        .frame(maxWidth: .infinity, minHeight: Self.editorMinHeight, alignment: .topLeading)
                } else {
                    rendered
                        // Opaque, to cover the editor.
                        .background { ColorRole.background.color.allowsHitTesting(false) }
                        // Only blocks with links get clicks; beside the link they mean the text.
                        .onTapGesture { focus.wrappedValue = .description }
                        .accessibilityAction(named: "Edit Description") { focus.wrappedValue = .description }
                }
            }
            .background { editor.accessibilityHidden(!isEditing) }
            .clipped()
            if model.description.changedElsewhere {
                ChangedElsewhereNote { model.description.takeStored() }
            }
        }
    }

    private var rendered: some View {
        ZStack(alignment: .topLeading) {
            if model.description.text.isEmpty {
                Text("Add description…")
                    .font(TextRole.body.font)
                    .foregroundStyle(ColorRole.trackerTextSecondary.color)
                    .allowsHitTesting(false)
            } else {
                MarkdownView(markdown: model.description.text, letsClicksThrough: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        // Every line in full, so that nothing of the editor is left uncovered.
        .fixedSize(horizontal: false, vertical: true)
    }

    private var editor: some View {
        TextEditor(text: $model.description.text)
            .font(TextRole.body.font)
            .lineSpacing(MarkdownStyle.lineSpacing)
            .scrollContentBackground(.hidden)
            .scrollDisabled(true)
            .padding(.horizontal, -Self.editorInset)
            .focused(focus, equals: .description)
            .leavesOnEscape(focus)
            .accessibilityLabel("Description")
    }

    private static let editorMinHeight: CGFloat = 80
    /// The room the text view keeps beside its text.
    private static let editorInset: CGFloat = 5
}

/// Tells the user that the text they are typing was changed elsewhere meanwhile, and offers that version.
private struct ChangedElsewhereNote: View {
    let useOther: () -> Void

    var body: some View {
        HStack(spacing: Spacing.small) {
            Text("Changed elsewhere while you were typing.")
                .foregroundStyle(ColorRole.trackerTextSecondary.color)
            Button("Use That Version", action: useOther)
                .buttonStyle(.link)
        }
        .font(TextRole.callout.font)
    }
}

extension View {
    /// Esc leaves the field, which saves it.
    func leavesOnEscape(_ focus: FocusState<TaskPageField?>.Binding) -> some View {
        onKeyPress(.escape) {
            focus.wrappedValue = nil
            return .handled
        }
    }
}
#endif
