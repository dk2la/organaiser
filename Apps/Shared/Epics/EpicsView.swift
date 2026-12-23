import OrganaiserCore
import OrganaiserDesign
import SwiftUI

/// The epics of a Project in the user's order, the closed ones below. A click opens the page of one.
struct EpicsView: View {
    @State private var model: EpicListModel
    @State private var isAdding = false
    @State private var deleting: EpicDetails?
    @FocusState private var isNaming: Bool
    private let open: (Epic.ID) -> Void

    init(commands: CommandLayer, projectID: Project.ID, open: @escaping (Epic.ID) -> Void) {
        self.open = open
        _model = State(initialValue: EpicListModel(commands: commands, projectID: projectID))
    }

    var body: some View {
        Group {
            if model.isGone {
                ContentUnavailableView("This Project no longer exists", systemImage: "folder.badge.questionmark")
            } else if model.project == nil {
                Color.clear  // Not nothing: the task that loads the epics needs a view.
            } else if model.epics.isEmpty, !isAdding {
                empty
            } else {
                list
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(ColorRole.background.color)
        .navigationTitle(model.project.map { "\($0.name): Epics" } ?? "Epics")
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .toolbar {
            ToolbarItem {
                Button("New Epic", systemImage: "plus", action: startAdding)
                    .help("New Epic")
                    .disabled(model.project == nil)
            }
        }
        .task { await model.follow() }
        .confirmationDialog(
            "Delete “\(deleting?.epic.name ?? "")”?", isPresented: isDeleting, presenting: deleting
        ) { epic in
            Button("Delete Epic", role: .destructive) { _Concurrency.Task { await model.delete(epic.id) } }
        } message: { _ in
            Text(EpicTexts.deleting)
        }
    }

    private var isDeleting: Binding<Bool> {
        Binding { deleting != nil } set: { if !$0 { deleting = nil } }
    }

    private var empty: some View {
        ContentUnavailableView {
            Label("No epics", systemImage: "square.stack.3d.up")
        } description: {
            Text("An epic gathers Tasks of the Project into a larger piece of work, with milestones as its stages.")
        } actions: {
            Button("New Epic", action: startAdding)
        }
    }

    private var list: some View {
        List {
            if let message = model.errorMessage {
                SettingsErrorMessage(message) { model.errorMessage = nil }
                    .listRowSeparator(.hidden)
            }
            rows(model.openEpics)
            if isAdding { newEpic }
            if !model.closedEpics.isEmpty {
                Section {
                    rows(model.closedEpics)
                } header: {
                    Text("Completed and canceled")
                        .font(TrackerMetrics.current.keyFont.font)
                        .foregroundStyle(ColorRole.trackerTextSecondary.color)
                }
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .environment(\.defaultMinListRowHeight, 1)
    }

    private func rows(_ epics: [EpicDetails]) -> some View {
        let days = RelativeDays.current()
        return ForEach(epics) { epic in
            EpicListRow(content: EpicRowContent(epic, on: days)) { open(epic.id) }
                .contextMenu { menu(epic) }
                .listRowSeparator(.hidden)
                .listRowInsets(EdgeInsets())
        }
        .onMove { offsets, target in _Concurrency.Task { await model.move(epics, from: offsets, to: target) } }
    }

    @ViewBuilder
    private func menu(_ epic: EpicDetails) -> some View {
        Button("Open") { open(epic.id) }
        Divider()
        // Dragging has an equivalent for the keyboard and VoiceOver.
        Button("Move Up") { _Concurrency.Task { await model.move(epic.id, by: -1) } }
            .disabled(!model.canMove(epic.id, by: -1))
        Button("Move Down") { _Concurrency.Task { await model.move(epic.id, by: 1) } }
            .disabled(!model.canMove(epic.id, by: 1))
        Divider()
        Button("Delete…", role: .destructive) { deleting = epic }
    }

    // MARK: A new epic

    private var newEpic: some View {
        HStack(spacing: TrackerMetrics.current.iconSpacing) {
            StatusIcon(StatusMark(epic: EpicState.backlog))
            TextField("Epic name", text: $model.newName)
                .textFieldStyle(.plain)
                .font(TrackerMetrics.current.titleFont.font)
                .focused($isNaming)
                .onSubmit(create)
                #if os(macOS)
                .onExitCommand(perform: stopAdding)
                #endif
        }
        .padding(.horizontal, TrackerMetrics.current.horizontalPadding)
        .frame(minHeight: TrackerMetrics.current.rowMinHeight)
        .listRowSeparator(.hidden)
        .listRowInsets(EdgeInsets())
        .onAppear { isNaming = true }
        .onChange(of: isNaming) {
            // Left without a name; a name that is there stays, so that nothing typed is lost.
            if !isNaming, model.newName.isEmpty { stopAdding() }
        }
    }

    private func startAdding() {
        isAdding = true
        isNaming = true
    }

    private func stopAdding() {
        model.newName = ""
        isAdding = false
    }

    /// Creates the epic and goes on to its page, where the rest is set.
    private func create() {
        guard !model.newName.trimmingCharacters(in: .whitespaces).isEmpty else { return stopAdding() }
        _Concurrency.Task {
            guard let id = await model.create() else { return }
            isAdding = false
            open(id)
        }
    }
}

private struct EpicListRow: View {
    let content: EpicRowContent
    let open: () -> Void
    @State private var isHovered = false

    var body: some View {
        #if os(macOS)
        EpicRow(content, state: isHovered ? .hovered : [])
            // Not a button: that would keep the row from being dragged.
            .onTapGesture(perform: open)
            .onHover { isHovered = $0 }
            .accessibilityAddTraits(.isButton)
            .accessibilityAction(.default, open)
        #else
        Button(action: open) { EpicRow(content) }.buttonStyle(TrackerRowButtonStyle())
        #endif
    }
}

/// What several screens say about epics.
enum EpicTexts {
    static let deleting = "Its milestones go with it. Its Tasks stay in the Project, without an epic. "
        + "The Activity log can undo it."
}
