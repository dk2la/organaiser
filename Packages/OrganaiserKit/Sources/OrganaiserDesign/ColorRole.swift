/// A semantic color: named by its role, not its value. One role per color token of the signed-off prototype
/// (`prototype/organizer-mvp.prototype.html`, "Design tokens"), except the paper and the yellow selection of Notes,
/// which went away with the redesign (#113); the raw value is the token's name there. The Tracker's roles
/// (`tracker-…`) are not in the prototype: it is no longer the reference for the Tracker. Each role has a light and a
/// dark value in `ColorPalette`; views use `role.color`.
///
/// Not roles: calendar colors and Project colors (user data).
public enum ColorRole: String, CaseIterable, Sendable {
    // MARK: Surfaces

    /// Window content, lists, the Task detail pane.
    case background = "color-background"
    /// Mac sidebar.
    case sidebar = "color-sidebar"
    /// Selected area in the sidebar.
    case sidebarSelected = "color-sidebar-selected"
    /// Selected Project in the sidebar.
    case sidebarSelectedSecondary = "color-sidebar-selected-secondary"
    /// The soft background behind cards: board, transcript strip.
    case surface = "color-surface"
    /// Status column on the board.
    case column = "color-column"
    /// Status column under a dragged Task.
    case dropTarget = "color-drop-target"
    /// Calendar day under a dragged Event.
    case calendarDropTarget = "color-calendar-drop-target"
    /// Task card, Proposal card.
    case card = "color-card"
    /// Sheets (Event editor, Edit Statuses, Project settings).
    case sheet = "color-sheet"
    /// The Capture sheet.
    case spotlight = "color-spotlight"
    /// Push buttons.
    case control = "color-control"
    /// Text fields and pop-up buttons.
    case field = "color-field"
    /// The "+ New Task" field in Backlog.
    case fieldNew = "color-field-new"
    /// Segmented control track.
    case segment = "color-segment"
    /// Selected segment.
    case segmentSelected = "color-segment-selected"
    case segmentText = "color-segment-text"
    case segmentSelectedText = "color-segment-selected-text"
    /// List row under the pointer.
    case rowHover = "color-row-hover"
    /// Hour lines and day borders in the Calendar.
    case hourLine = "color-hour-line"
    /// Today's column in the week view.
    case todayColumn = "color-today-column"
    case todayColumnLine = "color-today-column-line"
    /// Dims the window behind a sheet.
    case overlay = "color-overlay"
    case toast = "color-toast"
    case onToast = "color-on-toast"
    case windowEdge = "color-window-edge"
    case sheetEdge = "color-sheet-edge"
    case shadowCard = "shadow-card"
    case shadowWindow = "shadow-window"
    case shadowSheet = "shadow-sheet"

    // MARK: Text

    /// Primary text.
    case text = "color-text"
    /// Secondary text, field labels, counts.
    case textSecondary = "color-text-secondary"
    /// Hour labels, completed Checklist items.
    case textTertiary = "color-text-tertiary"
    /// Days outside the month.
    case textQuaternary = "color-text-quaternary"
    /// Legend, Proposal details.
    case textLabel = "color-text-label"
    /// Capture transcript.
    case textTranscript = "color-text-transcript"
    /// Monospace Task key.
    case taskKey = "color-task-key"
    /// Buttons that do the main thing, ticked checkboxes, links and selection (redesign prototype `--acc`). The root
    /// views set it as their tint, so `.tint` is this color too.
    case accent = "redesign-accent"
    case onAccent = "color-on-accent"
    /// Destructive buttons, errors.
    case danger = "color-danger"

    // MARK: Separators and borders

    case separator = "color-separator"
    /// Row separators inside lists.
    case separatorSecondary = "color-separator-secondary"
    case controlBorder = "color-control-border"
    case fieldBorderDashed = "color-field-border-dashed"

    // MARK: Organaiser identity

    /// The red Capture button, the recording wave.
    case capture = "color-capture"
    case onCapture = "color-on-capture"
    /// Glow under the floating iPhone Capture button.
    case captureShadow = "color-capture-shadow"
    /// Today's red circle.
    case today = "color-today"
    case onToday = "color-on-today"
    /// The current-time line.
    case nowLine = "color-now-line"
    /// "Turning your Capture into Proposals" spinner.
    case processing = "color-processing"
    /// Dot for Tasks without a Project.
    case untriaged = "color-untriaged"
    case eventText = "color-event-text"

    // MARK: Pills

    /// Deadline far away, Checklist count, Scheduled, You.
    case pillNeutralBackground = "pill-neutral-bg"
    /// Deadline far away, Checklist count, Scheduled, You.
    case pillNeutralText = "pill-neutral-text"
    /// Overdue Deadline.
    case pillOverdueBackground = "pill-overdue-bg"
    /// Overdue Deadline.
    case pillOverdueText = "pill-overdue-text"
    /// Deadline within 2 days; queued Capture.
    case pillDueSoonBackground = "pill-due-soon-bg"
    /// Deadline within 2 days; queued Capture.
    case pillDueSoonText = "pill-due-soon-text"
    /// Planned date; transcribed Capture.
    case pillPlannedBackground = "pill-planned-bg"
    /// Planned date; transcribed Capture.
    case pillPlannedText = "pill-planned-text"
    /// Confirmed Proposal, processed Capture.
    case pillSuccessBackground = "pill-success-bg"
    /// Confirmed Proposal, processed Capture.
    case pillSuccessText = "pill-success-text"
    /// Agent Actor, Recurring Event, made from a Capture.
    case pillAgentBackground = "pill-agent-bg"
    /// Agent Actor, Recurring Event, made from a Capture.
    case pillAgentText = "pill-agent-text"

    // MARK: Priority (the glyph next to the Task key)

    case priorityHigh = "priority-high"
    case priorityMedium = "priority-medium"
    case priorityLow = "priority-low"
    case priorityNone = "priority-none"

    // MARK: Proposals

    /// Type tint: the card's left edge.
    case proposalEvent = "proposal-event"
    case proposalTask = "proposal-task"
    case proposalNote = "proposal-note"
    case proposalProject = "proposal-project"
    /// Confirmed or edited Proposal: border.
    case proposalConfirmed = "color-proposal-confirmed"
    case proposalConfirmedBackground = "color-proposal-confirmed-bg"
    /// Proposal type switch.
    case chip = "color-chip"
    case chipText = "color-chip-text"
    case chipSelected = "color-chip-selected"
    case onChipSelected = "color-on-chip-selected"

    // MARK: IPhone

    /// IOS systemBackground.
    case phoneBackground = "color-phone-background"
    /// Tab bar.
    case bar = "color-bar"
    case tabInactive = "color-tab-inactive"
    /// IOS grouped list background.
    case groupedBackground = "color-grouped-background"
    case groupedCell = "color-grouped-cell"

    // MARK: Tracker (rows, cards, group headers and the sidebar)

    /// Task keys, counts and dates that need no attention.
    case trackerTextSecondary = "tracker-text-secondary"
    /// The thin border of a card.
    case trackerBorder = "tracker-border"
    /// A row or card under the pointer; drawn over its surface.
    case trackerHover = "tracker-hover"
    /// The row or card the keyboard acts on; drawn over its surface.
    case trackerHighlight = "tracker-highlight"
    /// The strip behind a group's name in a list.
    case trackerGroupHeader = "tracker-group-header"
    /// Status icons of Backlog, Unstarted and Canceled.
    case trackerStatusIdle = "tracker-status-idle"
    case trackerStatusStarted = "tracker-status-started"
    case trackerStatusCompleted = "tracker-status-completed"
    /// The filled bars of a priority icon, and the dashes of no priority.
    case trackerPriority = "tracker-priority"
    /// The bars of a priority icon that are not filled.
    case trackerPriorityUnfilled = "tracker-priority-unfilled"
    case trackerPriorityUrgent = "tracker-priority-urgent"
    /// A Deadline that is today or has passed.
    case trackerDateDue = "tracker-date-due"
    /// A Deadline within a week.
    case trackerDateSoon = "tracker-date-soon"
    /// The mark of a Task that another one blocks.
    case trackerBlocked = "tracker-blocked"
    /// Behind the white symbols that a swiped row shows on the iPhone.
    case trackerSwipeComplete = "tracker-swipe-complete"
    case trackerSwipePlan = "tracker-swipe-plan"
    case trackerSwipeTrash = "tracker-swipe-trash"
    /// The dot of a label, by its `LabelColor`.
    case trackerLabelGray = "tracker-label-gray"
    case trackerLabelRed = "tracker-label-red"
    case trackerLabelOrange = "tracker-label-orange"
    case trackerLabelYellow = "tracker-label-yellow"
    case trackerLabelGreen = "tracker-label-green"
    case trackerLabelTeal = "tracker-label-teal"
    case trackerLabelBlue = "tracker-label-blue"
    case trackerLabelPurple = "tracker-label-purple"
    case trackerLabelPink = "tracker-label-pink"
}

public extension ColorRole {
    /// The role for a prototype token name such as `color-text-secondary`, if there is one.
    init?(token: String) {
        self.init(rawValue: token)
    }

    /// The prototype token name, such as `color-text-secondary`.
    var token: String { rawValue }
}
