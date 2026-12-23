import OrganaiserCore
import OrganaiserDesign
import SwiftUI

/// A Task to open, e.g. from its Event or from a Task link.
struct OpenedTask: Identifiable, Equatable {
    let id: UUID
}

extension View {
    /// Opens the Task that `task` is set to: on the Mac as the page every Task has, over what the user is looking
    /// at; on the iPhone in a sheet.
    func opensTask(_ task: Binding<OpenedTask?>, commands: CommandLayer) -> some View {
        modifier(TaskOpener(commands: commands, task: task))
    }

    /// Opens the Task of a Task link (`organaiser://task/<id>`), e.g. clicked in another calendar app.
    func opensTaskLinks(commands: CommandLayer) -> some View {
        modifier(TaskLinkOpener(commands: commands))
    }
}

private struct TaskOpener: ViewModifier {
    let commands: CommandLayer
    @Binding var task: OpenedTask?
    #if os(macOS)
    @Environment(AppNavigator.self) private var navigator
    #endif

    func body(content: Content) -> some View {
        #if os(macOS)
        content.onChange(of: task) {
            guard let opened = task else { return }
            task = nil
            navigator.open(task: opened.id)
        }
        #else
        content.sheet(item: $task) { TaskDetailView(commands: commands, taskID: $0.id) }
        #endif
    }
}

private struct TaskLinkOpener: ViewModifier {
    let commands: CommandLayer
    @State private var openedTask: OpenedTask?

    func body(content: Content) -> some View {
        content
            // Open the link in this window instead of a new one (macOS).
            .handlesExternalEvents(preferring: [TaskLink.scheme], allowing: ["*"])
            .onOpenURL { url in
                if let id = TaskLink.taskID(in: url) { openedTask = OpenedTask(id: id) }
            }
            .opensTask($openedTask, commands: commands)
    }
}

/// The Event editor's link back to the Task the Event was scheduled for.
struct EventTaskSection: View {
    let taskID: UUID
    let commands: CommandLayer
    /// Whether the editor holds changes, which opening the Task on the Mac would drop.
    let hasChanges: Bool
    #if os(macOS)
    @Environment(AppNavigator.self) private var navigator
    @Environment(\.dismiss) private var dismiss
    #else
    @State private var openedTask: OpenedTask?
    #endif

    var body: some View {
        Section {
            #if os(macOS)
            Button("Open Task", systemImage: "checklist") {
                // The page opens in the window under the editor.
                navigator.open(task: taskID)
                dismiss()
            }
            .disabled(hasChanges)
            .help(hasChanges ? "Save or cancel your changes first" : "Open the Task this Event was scheduled for")
            #else
            Button("Open Task", systemImage: "checklist") { openedTask = OpenedTask(id: taskID) }
                .opensTask($openedTask, commands: commands)
            #endif
        } header: {
            SectionHeader("Task")
        }
    }
}
