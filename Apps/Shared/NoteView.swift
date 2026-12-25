import OrganaiserCore
import OrganaiserDesign
import SwiftUI

/// A stored Note on a screen of its own, opened from a Task.
struct NoteView: View {
    @State private var page: NotePageModel
    private let close: () -> Void

    init(commands: CommandLayer, noteID: Note.ID, close: @escaping () -> Void) {
        self.close = close
        _page = State(initialValue: NotePageModel(commands: commands, noteID: noteID))
    }

    var body: some View {
        #if os(macOS)
        PlainNotePage(page: page, delete: delete)
            .screenBar("Note")
        #else
        PlainNotePage(
            page: page, openNote: { page = NotePageModel(commands: page.commands, noteID: $0) }, leave: close,
            delete: delete)
            .id(ObjectIdentifier(page))
        #endif
    }

    private func delete() {
        _Concurrency.Task { if await page.delete() { close() } }
    }
}

/// An open Note outside the Notes screen of the Mac, where neither keys nor the command palette act on it.
struct PlainNotePage: View {
    let page: NotePageModel
    /// Escape was pressed in the text.
    var leaveText: () -> Void = {}
    #if os(iOS)
    /// Shows another Note in place of this one.
    let openNote: (Note.ID) -> Void
    /// Closes the Note, when it covers the tabs, to go to the Tracker.
    var leave: () -> Void = {}
    #endif
    let delete: () -> Void
    @State private var openedTask: OpenedTask?
    /// An Event that was to be opened and is gone.
    @State private var missingEvent: String?
    #if os(macOS)
    @Environment(AppNavigator.self) private var navigator
    #else
    @Environment(TaskActionsModel.self) private var actions: TaskActionsModel?
    @State private var openedEvent: EventForm?
    #endif

    var body: some View {
        NotePageView(page: page, handlers: NotePageView.Handlers(
            leaveText: leaveText,
            find: { _Concurrency.Task { await page.find() } },
            finishDictation: { _Concurrency.Task { await page.finishDictation() } },
            delete: delete,
            addAll: { _Concurrency.Task { await page.found.addAll() } },
            open: { row in _Concurrency.Task { await open(row) } }))
            .opensTask($openedTask, commands: page.commands)
            #if os(iOS)
            .eventEditor($openedEvent, commands: page.commands, calendars: page.found.choices.calendars) {
                await page.found.refresh()
            }
            #endif
            .alert(
                "“\(missingEvent ?? "")” is no longer in your calendars.",
                isPresented: Binding { missingEvent != nil } set: { if !$0 { missingEvent = nil } }
            ) {}
    }

    private func open(_ row: NoteFindingsModel.Row) async {
        switch row.item {
        case .task(let id, _)?: openedTask = OpenedTask(id: id)
        case .event(_, let title)?:
            guard let event = await page.found.event(of: row) else { return missingEvent = title }
            #if os(macOS)
            navigator.perform(.showEvent(event))
            #else
            await page.found.loadChoices()
            openedEvent = EventForm(editing: event)
            #endif
        #if os(macOS)
        case .note(let id, _)?: navigator.open(note: id)
        case .project?: break
        #else
        case .note(let id, _)?: openNote(id)
        case .project(let id, _)?:
            leave()
            actions?.showProject(id)
        #endif
        case nil: break
        }
    }
}

/// An open Note (redesign prototype `.page`): what can be done with it on a line above the text, and the Tasks and
/// Events found in it below. It saves itself (see `NotePageModel`).
struct NotePageView: View {
    let page: NotePageModel
    let handlers: Handlers

    struct Handlers {
        /// Escape was pressed in the text.
        var leaveText: () -> Void = {}
        /// Lets the user choose the Project in the command palette; without it there is a menu.
        var pickProject: (() -> Void)?
        /// "Find Tasks and Events".
        let find: () -> Void
        /// Tries again what failed after the Note was dictated.
        let finishDictation: () -> Void
        let delete: () -> Void
        /// Adds everything that was found.
        let addAll: () -> Void
        /// Opens what a row was added as.
        let open: (NoteFindingsModel.Row) -> Void
        /// Whether the keys act on the rows, and messages show at the bottom of the window.
        var isNotesScreen = false
    }

    var body: some View {
        GeometryReader { area in
            ScrollViewReader { scroll in
                ScrollView {
                    content
                        .frame(minHeight: area.size.height, alignment: .top)
                        // A click beside or below the text starts writing.
                        .contentShape(Rectangle())
                        .onTapGesture { page.putCursorInText() }
                }
                .onChange(of: page.found.highlightedID) { old, row in
                    guard let row else { return }
                    // All of them when they appear, once they have their place.
                    if old == nil {
                        DispatchQueue.main.async { scroll.scrollTo(Self.findingsID) }
                    } else {
                        scroll.scrollTo(row)
                    }
                }
                .onChange(of: page.dictation.isShowingTranscript) {
                    guard page.dictation.isShowingTranscript else { return }
                    DispatchQueue.main.async { scroll.scrollTo(Self.transcriptID) }
                }
            }
        }
        .pageBackground()
        #if os(iOS)
        .scrollDismissesKeyboard(.interactively)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .leavesText(when: page.found.isFinding)
        .savesTypedTexts(of: page)
        #if os(macOS)
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didResignActiveNotification)) { _ in
            _Concurrency.Task { await page.saveChangedTexts() }
        }
        #endif
        .task { await page.follow() }
    }

    private var content: some View {
        VStack(alignment: .leading, spacing: 0) {
            NoteProperties(page: page, handlers: handlers)
            NoteMessages(page: page)
            if page.isLoaded { editor }
            if page.dictation.isShowingTranscript, let transcript = page.dictation.transcript {
                NoteTranscriptView(transcript: transcript) { page.dictation.hideTranscript() }
                    .id(Self.transcriptID)
            }
            NoteFindingsView(page: page, handlers: handlers)
                .id(Self.findingsID)
            Color.clear.containerRelativeFrame(.vertical) { height, _ in height * 0.3 }
        }
        .padding(.horizontal, NoteStyle.for(.current).horizontalPadding)
        .padding(.top, Self.topPadding)
        .frame(maxWidth: NoteStyle.textWidth)
        .frame(maxWidth: .infinity)
    }

    private var editor: some View {
        NoteTextEditor(text: page.text, wantsCursor: page.wantsCursor, actions: NoteTextEditor.Actions(
            type: { page.type($0) },
            begin: { page.beginWriting() },
            end: { _Concurrency.Task { await page.endWriting() } },
            escape: { handlers.leaveText() },
            cursorIsPlaced: { page.cursorIsPlaced() }))
    }

    private static let findingsID = "found"
    private static let transcriptID = "transcript"
    #if os(macOS)
    private static let topPadding: CGFloat = 30
    #else
    private static let topPadding: CGFloat = Spacing.medium
    #endif
}

/// The line above the text (prototype `.props`): the Project, "Find Tasks" and Trash.
private struct NoteProperties: View {
    let page: NotePageModel
    let handlers: NotePageView.Handlers

    var body: some View {
        line
            .buttonStyle(ChipButtonStyle())
            .padding(.bottom, 18)
    }

    #if os(macOS)
    private var line: some View {
        WrappingLayout(spacing: Spacing.xSmall) {
            buttons()
            trash
        }
        .padding(.leading, -Spacing.medium)
    }
    #else
    /// One line, except with a large text size.
    private var line: some View {
        HStack(alignment: .top, spacing: 0) {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: Spacing.xSmall) { buttons() }
                HStack(spacing: 0) { buttons(isShort: true) }
                WrappingLayout(spacing: Spacing.xSmall) { buttons() }
            }
            Spacer(minLength: 0)
            trash
        }
        .padding(.horizontal, -Spacing.medium)
    }
    #endif

    @ViewBuilder
    private func buttons(isShort: Bool = false) -> some View {
        project(isShort: isShort)
        Button(action: handlers.find) {
            AppIcon(.spark)
            Text("Find Tasks")
        }
        .help(AppAction.findTasks.title)
        .accessibilityLabel(AppAction.findTasks.title)
        .disabled(page.isEmpty)
        // In the Notes screen of the Mac the command palette has it.
        if page.dictation.transcript != nil, !handlers.isNotesScreen { transcriptButton }
    }

    private var trash: some View {
        Button(action: handlers.delete) { AppIcon(.trash) }
            .help(AppAction.moveToTrash.tooltip)
            .accessibilityLabel(AppAction.moveToTrash.title)
    }

    private var transcriptButton: some View {
        Button {
            if !page.dictation.hideTranscript() { page.dictation.showTranscript() }
        } label: {
            AppIcon(.microphone)
            Text("Transcript")
        }
        .help(page.dictation.isShowingTranscript ? "Hide Transcript" : AppAction.showTranscript.title)
    }

    @ViewBuilder
    private func project(isShort: Bool) -> some View {
        if let pickProject = handlers.pickProject {
            Button(action: pickProject) { projectLabel(isShort: isShort) }
                .help("Project (\(AppAction.moveToProject.menuKeys?.description ?? ""))")
        } else {
            Menu {
                Picker("Project", selection: Binding(get: { page.project?.key }, set: { key in
                    _Concurrency.Task { await page.setProject(key: key) }
                })) {
                    Text("No Project").tag(String?.none)
                    ForEach(page.projects) { project in
                        Text("\(project.name) (\(project.key))").tag(Optional(project.key))
                    }
                }
                .pickerStyle(.inline)
            } label: {
                projectLabel(isShort: isShort)
            }
            .menuStyle(.button)
            .menuIndicator(.hidden)
            .fixedSize()
            .help("Project")
        }
    }

    @ViewBuilder
    private func projectLabel(isShort: Bool) -> some View {
        let name = page.project?.name ?? "Add to Project"
        AppIcon(.folder)
        Text(isShort && page.project == nil ? "Project" : name).accessibilityLabel(name)
    }
}

/// What the user has to know about the Note, in dim lines above the text.
private struct NoteMessages: View {
    let page: NotePageModel

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.xSmall) {
            if let message = page.errorMessage {
                Text(message).foregroundStyle(ColorRole.danger.color)
            }
            if page.isGone {
                Text("This Note was deleted. Writing on brings it back.")
            }
            if page.changedElsewhere {
                HStack(spacing: Spacing.medium) {
                    Text("Changed elsewhere while you were writing.")
                    Button("Use That Version") { page.takeOtherVersion() }
                        .buttonStyle(LinkButtonStyle())
                }
            }
        }
        .font(TextRole.callout.font)
        .foregroundStyle(ColorRole.textSecondary.color)
        .padding(.bottom, isEmpty ? 0 : Spacing.large)
    }

    private var isEmpty: Bool { page.errorMessage == nil && !page.isGone && !page.changedElsewhere }
}

/// A way out in a line of text (prototype `#toast button`).
struct LinkButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(ColorRole.accent.color)
            .opacity(configuration.isPressed ? 0.7 : 1)
            .contentShape(Rectangle())
    }
}

private extension View {
    /// The cursor leaves the text when `leaves` becomes true, so that the keys are for the page.
    func leavesText(when leaves: Bool) -> some View {
        #if os(macOS)
        background(CursorTaker(takes: leaves).accessibilityHidden(true))
        #else
        onChange(of: leaves) {
            guard leaves else { return }
            UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
        }
        #endif
    }
}

#if os(macOS)
private struct CursorTaker: NSViewRepresentable {
    let takes: Bool

    final class Coordinator { var took = false }

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> NSView { NSView() }

    func updateNSView(_ view: NSView, context: Context) {
        defer { context.coordinator.took = takes }
        guard takes, !context.coordinator.took else { return }
        // Not while SwiftUI updates its views.
        DispatchQueue.main.async { [weak view] in view?.window?.makeFirstResponder(nil) }
    }
}
#endif
