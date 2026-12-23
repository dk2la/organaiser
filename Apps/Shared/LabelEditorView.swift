import OrganaiserCore
import OrganaiserDesign
import SwiftUI

/// All labels: rename, recolor, move between shared and a Project, delete, and add. For the Mac and the iPhone.
struct LabelEditorView: View {
    @State private var model: LabelListModel
    @Environment(\.dismiss) private var dismiss

    /// - Parameter projectID: the Project the user comes from, for which a new label is made.
    init(commands: CommandLayer, projectID: Project.ID?) {
        self.init(model: LabelListModel(commands: commands, projectID: projectID))
    }

    init(model: LabelListModel) {
        _model = State(initialValue: model)
    }

    var body: some View {
        NavigationStack {
            Form {
                newLabel
                ForEach(model.groups) { group in
                    Section {
                        ForEach(group.labels) { LabelRow(label: $0, model: model) }
                    } header: {
                        SectionHeader(group.project?.name ?? "All Projects")
                    }
                }
            }
            .formStyle(.grouped)
            .safeAreaInset(edge: .bottom, spacing: 0) { deleted }
            .navigationTitle("Labels")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
            .task { await model.follow() }
        }
        #if os(macOS)
        .frame(minWidth: 440, minHeight: 480)
        #endif
    }

    private var newLabel: some View {
        Section {
            NewLabelRow(model: model)
            if !model.projects.isEmpty {
                Picker("For", selection: $model.newProjectID) {
                    Text("All Projects").tag(Project.ID?.none)
                    ForEach(model.projects) { Text($0.name).tag(Optional($0.id)) }
                }
            }
            if let message = model.errorMessage {
                Text(message).foregroundStyle(ColorRole.danger.color)
            }
        } footer: {
            Text("A label of a Project is only for the Tasks of that Project.")
        }
    }

    @ViewBuilder private var deleted: some View {
        if let label = model.deleted {
            DeletedLabelRow(label: label, model: model)
            .padding(.horizontal, Spacing.xLarge)
            .padding(.vertical, Spacing.medium)
            .background(ColorRole.card.color)
            .overlay(alignment: .top) { Divider() }
        }
    }
}

/// The field for a new label.
struct NewLabelRow: View {
    @Bindable var model: LabelListModel
    @FocusState private var isNaming: Bool

    var body: some View {
        HStack {
            TextField("New label", text: $model.newName, prompt: Text("New label"))
                .labelsHidden()
                .multilineTextAlignment(.leading)
                .focused($isNaming)
                .onSubmit(add)
            Button("Add", action: add).disabled(!model.canAdd)
        }
    }

    private func add() {
        _Concurrency.Task { await model.add() }
        isNaming = true  // Ready for the next one.
    }
}

/// Says that a label is gone and brings it back.
struct DeletedLabelRow: View {
    let label: TaskLabel
    let model: LabelListModel

    var body: some View {
        HStack(spacing: Spacing.medium) {
            Text("Deleted “\(label.name)” and took it off its Tasks.")
            Spacer()
            Button("Undo") { _Concurrency.Task { await model.undoDelete() } }
        }
        .font(TextRole.callout.font)
    }
}

/// One label: its color, its name, edited in place, and where it belongs.
struct LabelRow: View {
    let label: TaskLabel
    let model: LabelListModel
    @State private var name = ""
    @FocusState private var isFocused: Bool

    var body: some View {
        HStack(spacing: Spacing.medium) {
            Menu {
                ForEach(LabelColor.allCases, id: \.self) { color in
                    Toggle(color.name, isOn: Binding { label.color == color } set: { _ in
                        _Concurrency.Task { await model.recolor(label, color) }
                    })
                }
            } label: {
                TaskPropertyIconView(.labels([label.color]))
            }
            .menuIndicator(.hidden)
            .buttonStyle(.plain)
            .fixedSize()
            .help("Change the color")
            .accessibilityLabel("Color: \(label.color.name)")
            TextField("Name", text: $name)
                .labelsHidden()
                .textFieldStyle(.plain)
                .multilineTextAlignment(.leading)
                .focused($isFocused)
                .onSubmit(rename)
                .onAppear { name = label.name }
                .onChange(of: label.name) { name = label.name }
                .onChange(of: isFocused) { _, isFocused in if !isFocused { rename() } }
            Menu("Actions", systemImage: "ellipsis") {
                Menu("Move To") {
                    if label.projectID != nil { move(to: nil) }
                    ForEach(model.projects.filter { $0.id != label.projectID }) { move(to: $0) }
                }
                Divider()
                Button("Delete", systemImage: "trash", role: .destructive) {
                    _Concurrency.Task { await model.delete(label) }
                }
            }
            .labelStyle(.iconOnly)
            .menuIndicator(.hidden)
            .buttonStyle(.borderless)
            .fixedSize()
        }
    }

    private func move(to project: Project?) -> some View {
        Button(project?.name ?? "All Projects") {
            _Concurrency.Task { await model.move(label, to: project) }
        }
    }

    private func rename() {
        _Concurrency.Task {
            // A name that is taken goes back, like an empty one; the message says why.
            if await !model.rename(label, to: name) { name = label.name }
        }
    }
}
