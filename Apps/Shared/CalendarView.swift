import OrganaiserCore
import OrganaiserDesign
import SwiftUI

/// The Calendar area: the Events of all the user's calendars in a week or a month. The highlighted Event has its panel
/// beside the grid on the Mac and in a sheet on the iPhone.
struct CalendarView: View {
    @State private var model: CalendarModel
    @Environment(AppNavigator.self) private var navigator: AppNavigator?
    @Environment(TaskActionsModel.self) private var actions: TaskActionsModel?

    init(commands: CommandLayer, calendarStore: any CalendarStore = AppDependencies.calendarStore) {
        _model = State(initialValue: CalendarModel(
            commands: commands, calendarStore: calendarStore, mode: CalendarPreferences.mode))
    }

    var body: some View {
        screen
            .task { await model.refresh() }
            .task { await model.followChanges() }
            .onAppear {
                guard let actions else { return }
                actions.screen = model.actions
                model.notify = { [weak actions] in actions?.notice = $0 }
            }
            .onChange(of: model.mode) { CalendarPreferences.mode = model.mode }
            .onAreaRequest(navigator) { navigator in
                if let event = navigator.takeShownEvent() {
                    await model.show(event)
                } else if navigator.take(.newEvent) {
                    await model.startNewEvent()
                }
            }
            .focusedSceneValue(
                \.calendarNavigation, model.isTyping || model.changes.question != nil ? nil : navigation)
    }

    #if os(macOS)
    private var screen: some View {
        HStack(spacing: 0) {
            VStack(spacing: 0) {
                CalendarProblem(message: model.errorMessage)
                switch model.mode {
                case .week: WeekGridView(model: model)
                case .month: MonthGridView(model: model)
                }
            }
            .overlay { CalendarAccessLine(model: model) }
            if let panel = model.panel {
                EventPanel(model: panel, isTyping: $model.isTyping, pickCalendar: { pickCalendar(for: panel) })
                    .id(ObjectIdentifier(panel))
                    .frame(width: CalendarLayout.panelWidth)
                    .edgeLine(.leading)
            }
        }
        .asksAboutRecurringEvents(model.changes)
        .screenBar(model.title) { CalendarTools(model: model) }
        .showsNotices(of: actions)
    }

    /// The calendars in the command palette, as every list to choose from.
    private func pickCalendar(for panel: EventPanelModel) {
        let options = panel.writableCalendars.map {
            CommandPaletteModel.Option(
                id: $0.id, title: $0.title, systemImage: "calendar", isCurrent: $0.id == panel.event.calendarID)
        }
        actions?.palette.pick("Move to Calendar…", for: panel.event.shownTitle, from: options) {
            panel.move(toCalendar: $0)
        }
    }
    #else
    private var screen: some View {
        VStack(spacing: 0) {
            CalendarHeader(model: model)
            ColorRole.separator.color.frame(height: 1)
            CalendarProblem(message: model.errorMessage)
            CalendarAccessLine(model: model)
            switch model.mode {
            case .week: DayTimelineView(model: model)
            case .month: MonthGridView(model: model)
            }
        }
        .navigationTitle("Calendar")
        .toolbar {
            ToolbarItem(placement: .principal) {
                Picker("View", selection: mode) {
                    ForEach(CalendarModel.Mode.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
                .fixedSize()
            }
        }
        .sheet(item: Binding(get: { model.panel }, set: { if $0 == nil { model.close() } })) { panel in
            EventSheet(model: panel, close: { model.close() })
        }
        // While the sheet is open it asks itself.
        .asksAboutRecurringEvents(model.changes, isEnabled: model.panel == nil)
    }

    private var mode: Binding<CalendarModel.Mode> {
        Binding(get: { model.mode }, set: { mode in _Concurrency.Task { await model.show(mode) } })
    }
    #endif

    /// The Go menu's Calendar items.
    private var navigation: CalendarNavigation {
        let model = model
        return CalendarNavigation(
            unit: model.mode.unit,
            showToday: { _Concurrency.Task { await model.showToday() } },
            showPrevious: { _Concurrency.Task { await model.showPrevious() } },
            showNext: { _Concurrency.Task { await model.showNext() } }
        )
    }
}

extension CalendarModel.Mode {
    /// The iPhone shows one day of the week at a time, the Mac the whole week.
    var title: String {
        switch self {
        #if os(iOS)
        case .week: "Day"
        #else
        case .week: "Week"
        #endif
        case .month: "Month"
        }
    }

    var unit: String { self == .week ? "Week" : "Month" }
}

/// Week or month, as the user left it on this device. A demo neither reads nor changes it.
private enum CalendarPreferences {
    private static let key = "calendar.viewMode"

    static var mode: CalendarModel.Mode {
        get {
            #if DEBUG
            if let demo = Demo.current { return demo.value("calendar").flatMap(CalendarModel.Mode.init) ?? .week }
            #endif
            return UserDefaults.standard.string(forKey: key).flatMap(CalendarModel.Mode.init) ?? .week
        }
        set { if AppAdapters.isLive { UserDefaults.standard.set(newValue.rawValue, forKey: key) } }
    }
}

#if os(macOS)
private extension View {
    /// What a key did, or why it did nothing.
    @ViewBuilder
    func showsNotices(of actions: TaskActionsModel?) -> some View {
        if let actions { showsTrackerMessages(of: actions) } else { self }
    }
}
#endif
