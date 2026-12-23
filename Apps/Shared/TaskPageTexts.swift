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
                .onSubmit { focus.wrappedValue = .descriptionPreview }
                .leavesOnEscape(focus)
            if model.title.changedElsewhere {
                ChangedElsewhereNote { model.title.takeStored() }
            }
        }
    }
}

/// The description: rendered Markdown that turns into its source while the user is in it.
struct TaskPageDescription: View {
    @Bindable var model: TaskPageModel
    let focus: FocusState<TaskPageField?>.Binding
    @State private var isEditing = false

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.xSmall) {
            if isEditing {
                editor
            } else {
                preview
            }
            if model.description.changedElsewhere {
                ChangedElsewhereNote { model.description.takeStored() }
            }
        }
        .onChange(of: focus.wrappedValue) { old, new in
            if new == .descriptionPreview { isEditing = true }
            if old == .description { isEditing = false }
        }
    }

    private var preview: some View {
        Group {
            if model.description.text.isEmpty {
                Text("Add description…")
                    .font(TextRole.body.font)
                    .foregroundStyle(ColorRole.trackerTextSecondary.color)
            } else {
                MarkdownView(markdown: model.description.text, isSelectable: false)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
        .onTapGesture { isEditing = true }
        .focusable(interactions: .edit)
        .focusEffectDisabled()
        .focused(focus, equals: .descriptionPreview)
        .pointerStyle(.horizontalText)
        .accessibilityAction(named: "Edit Description") { isEditing = true }
    }

    /// A text editor as tall as its text: the text laid out behind it gives the height.
    private var editor: some View {
        Text(model.description.text + " ")
            .font(TextRole.body.font)
            .lineSpacing(MarkdownStyle.lineSpacing)
            .hidden()
            .frame(maxWidth: .infinity, minHeight: Self.editorMinHeight, alignment: .topLeading)
            .overlay {
                TextEditor(text: $model.description.text)
                    .font(TextRole.body.font)
                    .lineSpacing(MarkdownStyle.lineSpacing)
                    .scrollContentBackground(.hidden)
                    .scrollDisabled(true)
                    .padding(.horizontal, -Self.editorInset)
                    .focused(focus, equals: .description)
                    .leavesOnEscape(focus)
                    .onAppear { focus.wrappedValue = .description }
            }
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
