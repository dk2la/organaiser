import OrganaiserCore
import OrganaiserDesign
import SwiftUI

/// The title of the Task page. It wraps, but Return ends it: a title is one line.
struct PhoneTaskTitle: View {
    @Bindable var model: TaskPageModel
    let focus: FocusState<TaskPageField?>.Binding

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.xSmall) {
            TextField("Title", text: $model.title.text, axis: .vertical)
                .endsOnReturn($model.title.text, stored: model.title.stored) { focus.wrappedValue = nil }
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

/// The description, which is written in place like the text of a Note.
struct PhoneTaskDescription: View {
    @Bindable var model: TaskPageModel
    let focus: FocusState<TaskPageField?>.Binding

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.xSmall) {
            DescriptionEditor(text: $model.description.text, focus: focus, field: .description)
                .frame(minHeight: TrackerMetrics.current.minimumTarget, alignment: .top)
                .contentShape(Rectangle())
                .onTapGesture { focus.wrappedValue = .description }
            if model.description.changedElsewhere {
                PhoneChangedElsewhereNote { model.description.takeStored() }
            }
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
