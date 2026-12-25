import Observation

/// Something a menu command asks an Area to do once it is shown.
public enum AreaRequest: Hashable, Sendable {
    case newNote
    case newEvent
    /// Put the cursor into the Tracker's search field.
    case searchTasks
    case showNote(Note.ID)
    /// Show the Note and look for Tasks and Events in it.
    case findInNote(Note.ID)
    /// Go to the day of the Event and open it.
    case showEvent(Event)

    /// The Area that handles the request.
    public var area: Area {
        switch self {
        case .searchTasks: .tracker
        case .newNote, .showNote, .findInNote: .notes
        case .newEvent, .showEvent: .calendar
        }
    }
}

/// A screen opened over an Area's own one.
public enum AppRoute: Hashable, Sendable {
    /// Every Project, to create and edit them. Only the iPhone has this page.
    case projects
    case projectSettings(Project.ID)
    /// The epics of a Project.
    case epics(Project.ID)
    case epic(Epic.ID)
    case task(Task.ID)
    case note(Note.ID)
    /// The Tasks written down but not created.
    case drafts
    case settings(SettingsPage)
}

/// Which Area a Mac window shows, the screens opened over it, and the request a menu command left for it. Menu
/// commands call `show(_:)` or `perform(_:)`; the Area's screen calls `take(_:)` when it appears or when a request
/// arrives, so a request made from another Area is handled after the switch.
@MainActor
@Observable
public final class AppNavigator {
    public var selectedArea: Area?
    public private(set) var request: AreaRequest?
    /// Which Notes are shown; the sidebar and the Notes screen share it.
    public var noteFilter = NoteFilter.allNotes
    /// The Project the Notes are filtered by.
    public var noteProject: Project.ID? {
        get { noteFilter.projectID }
        set { noteFilter = newValue.map { .project(id: $0) } ?? .allNotes }
    }
    /// The Note that was open last, to find it open again after a look elsewhere.
    @ObservationIgnored public var lastNote: Note.ID?
    /// The screens over each Area, the one on top last.
    private var paths: [Area: [AppRoute]] = [:]

    public init(selectedArea: Area? = .notes) {
        self.selectedArea = selectedArea
    }

    /// Switches to the Area, as the user left it.
    public func show(_ area: Area) {
        selectedArea = area
    }

    /// Switches to the Area's own screen.
    public func showStart(of area: Area) {
        closeScreens(over: area)
        selectedArea = area
    }

    /// Opens the request's Area and leaves the request for it. A newer request replaces an older one.
    public func perform(_ request: AreaRequest) {
        showStart(of: request.area)
        self.request = request
    }

    /// True (once) if `request` is pending; it is then cleared.
    public func take(_ request: AreaRequest) -> Bool {
        guard self.request == request else { return false }
        self.request = nil
        return true
    }

    /// The Note to show, once.
    public func takeShownNote() -> Note.ID? {
        guard case .showNote(let id)? = request else { return nil }
        request = nil
        return id
    }

    /// The Note to show and to look for Tasks and Events in, once.
    public func takeNoteToFindIn() -> Note.ID? {
        guard case .findInNote(let id)? = request else { return nil }
        request = nil
        return id
    }

    /// The Event to show, once.
    public func takeShownEvent() -> Event? {
        guard case .showEvent(let event)? = request else { return nil }
        request = nil
        return event
    }

    // MARK: Screens over an Area

    /// The screens over the selected Area, the one on top last.
    public var path: [AppRoute] { selectedArea.map(path(over:)) ?? [] }

    public func path(over area: Area) -> [AppRoute] { paths[area] ?? [] }

    public func setPath(_ path: [AppRoute], over area: Area) {
        if path != self.path(over: area) { paths[area] = path }
    }

    public func closeScreens(over area: Area) { setPath([], over: area) }

    /// The Task whose page the user sees.
    public var openTask: Task.ID? {
        if case .task(let id)? = path.last { id } else { nil }
    }

    /// Opens a Task's page over whatever the user is looking at: the one way to a Task in the Mac app. Going back
    /// returns there.
    public func open(task: Task.ID) { open(.task(task)) }

    public func open(note: Note.ID) { open(.note(note)) }

    /// Goes back to a screen that is open already instead of opening it twice.
    public func open(_ route: AppRoute) {
        guard let area = selectedArea else { return }
        setPath(path.prefix { $0 != route } + [route], over: area)
    }

    /// Leaves the screen on top.
    public func goBack() {
        if let area = selectedArea { setPath(path.dropLast(), over: area) }
    }

    /// Closes the page of a Task that is gone.
    public func close(task: Task.ID) {
        for (area, path) in paths { setPath(path.filter { $0 != .task(task) }, over: area) }
    }
}
