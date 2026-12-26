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

/// The description, written in place; Esc leaves it.
struct TaskPageDescription: View {
    @Bindable var model: TaskPageModel
    let focus: FocusState<TaskPageField?>.Binding

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.xSmall) {
            DescriptionEditor(text: $model.description.text, focus: focus, field: .description)
            if model.description.changedElsewhere {
                ChangedElsewhereNote { model.description.takeStored() }
            }
        }
    }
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
