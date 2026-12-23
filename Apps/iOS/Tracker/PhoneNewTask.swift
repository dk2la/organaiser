import OrganaiserCore
import OrganaiserDesign
import SwiftUI

/// The sheet to write a new Task's title. Return creates the Task and leaves the sheet open for the next one.
struct PhoneNewTask: View {
    let tracker: TrackerModel
    @State private var height: CGFloat = 130
    @State private var createdCount = 0
    @FocusState private var isFocused: Bool
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.medium) {
            HStack {
                Text(prompt)
                    .font(TextRole.headline.font)
                    .foregroundStyle(ColorRole.text.color)
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                Button("Done") { dismiss() }
                    .frame(minHeight: TrackerMetrics.current.minimumTarget)
            }
            HStack(spacing: Spacing.medium) {
                TextField("Title", text: title)
                    .font(TextRole.body.font)
                    .submitLabel(.done)
                    .focused($isFocused)
                    .onSubmit { create() }
                Button("Add Task", systemImage: "arrow.up.circle.fill") { create() }
                    .labelStyle(.iconOnly)
                    .font(TextRole.title2.font)
                    .frame(
                        minWidth: TrackerMetrics.current.minimumTarget, minHeight: TrackerMetrics.current.minimumTarget)
                    .disabled(title.wrappedValue.allSatisfy(\.isWhitespace))
            }
            if let message = tracker.newTask?.errorMessage {
                Text(message).font(TextRole.callout.font).foregroundStyle(ColorRole.danger.color)
            }
        }
        .padding(.horizontal, Spacing.xLarge)
        .padding(.top, Spacing.xLarge)
        .padding(.bottom, Spacing.medium)
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height = $0 }
        .frame(maxHeight: .infinity, alignment: .top)
        .presentationDetents([.height(height)])
        .presentationBackground(ColorRole.background.color)
        .sensoryFeedback(.success, trigger: createdCount)
        .onAppear { isFocused = true }
    }

    private var prompt: String { tracker.newTask?.prompt ?? "New Task" }

    private var title: Binding<String> {
        Binding(get: { tracker.newTask?.title ?? "" }, set: { tracker.newTask?.title = $0 })
    }

    private func create() {
        isFocused = true
        _Concurrency.Task {
            await tracker.createTask()
            if tracker.newTask?.errorMessage == nil { createdCount += 1 }
        }
    }
}
