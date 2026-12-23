import OrganaiserCore
import OrganaiserDesign
import SwiftUI

/// The title of the Task page. It wraps, but Return ends it: a title is one line.
struct PhoneTaskTitle: View {
    @Bindable var model: TaskPageModel
    let focus: FocusState<PhoneTaskField?>.Binding

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.xSmall) {
            TextField("Title", text: $model.title.text, axis: .vertical)
                .endsOnReturn($model.title.text) { focus.wrappedValue = nil }
                .font(TextRole.title2.font.weight(.semibold))
                .foregroundStyle(ColorRole.text.color)
                .submitLabel(.done)
                .focused(focus, equals: .title)
            if model.title.changedElsewhere {
                PhoneChangedElsewhereNote { model.title.takeStored() }
            }
        }
    }
}

/// The description: rendered Markdown, which a tap turns into its source to edit.
struct PhoneTaskDescription: View {
    @Bindable var model: TaskPageModel
    let focus: FocusState<PhoneTaskField?>.Binding
    /// The field has to be on the screen before it can take the focus.
    @State private var isEditing = false

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.xSmall) {
            if isEditing {
                TextField("Add description…", text: $model.description.text, axis: .vertical)
                    .font(TextRole.body.font)
                    .lineSpacing(MarkdownStyle.lineSpacing)
                    .focused(focus, equals: .description)
                    .onAppear { focus.wrappedValue = .description }
                    .accessibilityLabel("Description")
            } else {
                rendered
                    .frame(
                        maxWidth: .infinity, minHeight: TrackerMetrics.current.minimumTarget, alignment: .topLeading)
                    .contentShape(Rectangle())
                    .onTapGesture { isEditing = true }
                    .accessibilityAction(named: "Edit Description") { isEditing = true }
            }
            if model.description.changedElsewhere {
                PhoneChangedElsewhereNote { model.description.takeStored() }
            }
        }
        .onChange(of: focus.wrappedValue) { old, new in
            if old == .description, new != .description { isEditing = false }
        }
    }

    @ViewBuilder private var rendered: some View {
        if model.description.text.isEmpty {
            Text("Add description…")
                .font(TextRole.body.font)
                .foregroundStyle(ColorRole.trackerTextSecondary.color)
                .accessibilityAddTraits(.isButton)
        } else {
            MarkdownView(markdown: model.description.text)
        }
    }
}

/// Tells the user that the text they are typing was changed elsewhere meanwhile, and offers that version.
private struct PhoneChangedElsewhereNote: View {
    let useOther: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Changed elsewhere while you were typing.")
                .foregroundStyle(ColorRole.trackerTextSecondary.color)
            Button("Use That Version", action: useOther)
                .frame(minHeight: TrackerMetrics.current.minimumTarget)
        }
        .font(TextRole.callout.font)
    }
}

extension View {
    /// For a field that wraps, where Return would start a new line: a typed or pasted line break becomes a space,
    /// and Return at the end ends the text.
    func endsOnReturn(_ text: Binding<String>, perform onReturn: @escaping () -> Void) -> some View {
        onChange(of: text.wrappedValue) { old, new in
            guard new.contains(where: \.isNewline) else { return }
            let isReturn = new.filter { !$0.isNewline } == old
            text.wrappedValue = isReturn
                ? old : new.split(whereSeparator: \.isNewline).joined(separator: " ")
            if isReturn { onReturn() }
        }
    }
}
