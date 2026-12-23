import OrganaiserCore
import OrganaiserDesign
import SwiftUI

/// One set of Statuses by category, as a section of a form. The Mac edits them: add, rename, reorder, recategorize
/// and delete; the only Status of a category can only be renamed. The iPhone only shows them.
struct StatusSetSection: View {
    @Bindable var model: StatusEditorModel
    /// The category a Status is being added to.
    @State private var addingTo: StatusCategory?
    @FocusState private var isNamingNew: Bool

    var body: some View {
        Section {
            if let message = model.errorMessage {
                SettingsErrorMessage(message) { model.errorMessage = nil }
            }
            ForEach(StatusCategory.allCases, id: \.self) { category in
                VStack(alignment: .leading, spacing: Spacing.xSmall) {
                    header(category)
                    ForEach(model.statuses(in: category)) { StatusRow(status: $0, model: model) }
                    if addingTo == category { newStatus(category) }
                }
            }
        } header: {
            Text("Statuses")
        } footer: {
            #if os(macOS)
            Text("Every category keeps at least one Status. The Tasks of a deleted Status move to the first other one.")
            #else
            Text("Statuses are set up on the Mac.")
            #endif
        }
    }

    private func header(_ category: StatusCategory) -> some View {
        HStack {
            Text(category.name)
                .font(TextRole.callout.font)
                .foregroundStyle(ColorRole.trackerTextSecondary.color)
                .accessibilityAddTraits(.isHeader)
            Spacer()
            #if os(macOS)
            Button("Add a Status to \(category.name)", systemImage: "plus") {
                model.newStatusName = ""
                addingTo = category
                isNamingNew = true
            }
            .labelStyle(.iconOnly)
            .buttonStyle(.borderless)
            .help("Add a Status to \(category.name)")
            #endif
        }
    }

    private func newStatus(_ category: StatusCategory) -> some View {
        HStack(spacing: Spacing.medium) {
            StatusIcon(StatusMark(category))
            TextField("Name", text: $model.newStatusName, prompt: Text("Status name"))
                .labelsHidden()
                .multilineTextAlignment(.leading)
                .focused($isNamingNew)
                .onSubmit { add(to: category) }
                .onChange(of: isNamingNew) { if !isNamingNew { add(to: category) } }
                #if os(macOS)
                .onExitCommand {
                    model.newStatusName = ""
                    addingTo = nil
                }
                #endif
        }
        .frame(minHeight: TrackerMetrics.current.minimumTarget)
        .onAppear { isNamingNew = true }
    }

    /// Adds the Status when it has a name; a refused name stays in its field.
    private func add(to category: StatusCategory) {
        guard addingTo == category else { return }
        guard !model.newStatusName.trimmingCharacters(in: .whitespaces).isEmpty else {
            addingTo = nil
            return
        }
        _Concurrency.Task {
            model.newStatusCategory = category
            await model.createStatus()
            if model.newStatusName.isEmpty { addingTo = nil }
        }
    }
}

/// One Status: its icon, its name (edited in place) and a menu to move, recategorize or delete it.
private struct StatusRow: View {
    let status: Status
    let model: StatusEditorModel
    @State private var name = ""
    @FocusState private var isFocused: Bool

    var body: some View {
        HStack(spacing: Spacing.medium) {
            StatusIcon(StatusMark(status, in: model.statuses))
            #if os(macOS)
            TextField("Name", text: $name)
                .labelsHidden()
                .multilineTextAlignment(.leading)
                .focused($isFocused)
                .onSubmit(rename)
                .onChange(of: isFocused) { if !isFocused { rename() } }
                .onAppear { name = status.name }
                .onChange(of: status.name) { name = status.name }
            menu
            #else
            Text(status.name)
            #endif
        }
        .frame(minHeight: TrackerMetrics.current.minimumTarget)
    }

    private func rename() {
        guard !name.trimmingCharacters(in: .whitespaces).isEmpty else {
            name = status.name
            return
        }
        _Concurrency.Task { await model.rename(status, to: name) }
    }

    private var menu: some View {
        Menu("Change \(status.name)", systemImage: "ellipsis") {
            Button("Move Up", systemImage: "chevron.up") { _Concurrency.Task { await model.move(status, by: -1) } }
                .disabled(!model.canMove(status, by: -1))
            Button("Move Down", systemImage: "chevron.down") { _Concurrency.Task { await model.move(status, by: 1) } }
                .disabled(!model.canMove(status, by: 1))
            Menu("Category") {
                ForEach(StatusCategory.allCases, id: \.self) { category in
                    Toggle(category.name, isOn: Binding(get: { category == status.category }, set: { _ in
                        _Concurrency.Task { await model.setCategory(of: status, to: category) }
                    }))
                    .disabled(category == status.category)
                }
            }
            .disabled(!model.canLeaveCategory(status))
            Divider()
            Button("Delete", systemImage: "trash", role: .destructive) {
                _Concurrency.Task { await model.delete(status) }
            }
            .disabled(!model.canLeaveCategory(status))
        }
        .labelStyle(.iconOnly)
        .menuIndicator(.hidden)
        .buttonStyle(.borderless)
        .fixedSize()
    }
}

/// The message of a command that failed, at the top of what it belongs to.
struct SettingsErrorMessage: View {
    private let message: String
    private let dismiss: () -> Void

    init(_ message: String, dismiss: @escaping () -> Void) {
        self.message = message
        self.dismiss = dismiss
    }

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: Spacing.medium) {
            Label(message, systemImage: "exclamationmark.triangle")
                .foregroundStyle(ColorRole.danger.color)
            Spacer(minLength: Spacing.medium)
            Button("Dismiss", systemImage: "xmark", action: dismiss)
                .labelStyle(.iconOnly)
                .buttonStyle(.borderless)
        }
    }
}
