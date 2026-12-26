import OrganaiserCore
import OrganaiserDesign
import SwiftUI

#if os(macOS)
/// The Calendar's tools in the bar: to other weeks or months and back, and between the two.
struct CalendarTools: View {
    let model: CalendarModel

    var body: some View {
        HStack(spacing: Spacing.tiny) {
            IconButton(
                "Previous \(model.mode.unit)", systemImage: "chevron.left", help: "Previous \(model.mode.unit) (K)"
            ) { run { await $0.showPrevious() } }
            Button(AppAction.showToday.title) { run { await $0.showToday() } }
                .buttonStyle(ChipButtonStyle())
                .help("Today (T)")
            IconButton("Next \(model.mode.unit)", systemImage: "chevron.right", help: "Next \(model.mode.unit) (J)") {
                run { await $0.showNext() }
            }
        }
        HStack(spacing: Spacing.tiny) {
            mode(.week, help: "Show Week (W)")
            mode(.month, help: "Show Month (M)")
        }
        .padding(.horizontal, Spacing.small)
    }

    private func mode(_ mode: CalendarModel.Mode, help: String) -> some View {
        let isShown = model.mode == mode
        return Button { run { await $0.show(mode) } } label: {
            Text(mode.title).foregroundStyle(isShown ? AnyShapeStyle(ColorRole.text.color) : AnyShapeStyle(.foreground))
        }
        .buttonStyle(ChipButtonStyle())
        .rowSurface(isOn: isShown, radius: Radius.control)
        .accessibilityAddTraits(isShown ? .isSelected : [])
        .help(help)
    }

    private func run(_ action: @escaping @MainActor (CalendarModel) async -> Void) {
        _Concurrency.Task { await action(model) }
    }
}
#else
/// The iPhone Calendar's header: the shown month, the previous, today and next buttons and New Event.
struct CalendarHeader: View {
    let model: CalendarModel

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.xSmall) {
            HStack(spacing: Spacing.xLarge) {
                button("Previous \(model.mode.unit)", systemImage: "chevron.left", .showPrevious) {
                    await model.showPrevious()
                }
                Button(AppAction.showToday.title) { _Concurrency.Task { await model.showToday() } }
                    .screenShortcutOutsideTheMac(.showToday)
                button("Next \(model.mode.unit)", systemImage: "chevron.right", .showNext) { await model.showNext() }
                Spacer()
                button(AppAction.newEvent.title, systemImage: "plus", .newEvent) {
                    if let day = model.selectedDay { model.startNewEvent(on: day) } else { await model.startNewEvent() }
                }
                .disabled(!model.canCreateEvents)
            }
            .buttonStyle(.borderless)
            Text(model.title)
                .font(TextRole.largeTitle.font.weight(.bold))
                .foregroundStyle(ColorRole.text.color)
        }
        .padding(.horizontal, Spacing.xLarge)
        .padding(.vertical, Spacing.medium)
    }

    private func button(
        _ title: String, systemImage: String, _ action: AppAction, run: @escaping @MainActor () async -> Void
    ) -> some View {
        Button { _Concurrency.Task { await run() } } label: { Label(title, systemImage: systemImage) }
            .labelStyle(.iconOnly)
            .screenShortcutOutsideTheMac(action)
    }
}
#endif

/// Why the Events could not be read or changed.
struct CalendarProblem: View {
    let message: String?

    var body: some View {
        if let message {
            Text(message)
                .font(TextRole.callout.font)
                .foregroundStyle(ColorRole.danger.color)
                .padding(Spacing.medium)
                .frame(maxWidth: .infinity)
                .edgeLine(.bottom)
        }
    }
}

/// Without access to the calendars the grid is empty, and this one line gives it.
struct CalendarAccessLine: View {
    let model: CalendarModel
    @Environment(\.openURL) private var openURL

    var body: some View {
        if let access = model.missingAccess {
            Button {
                _Concurrency.Task {
                    // The system asks only once. After that the user has to go to its settings.
                    if await !model.requestAccess(), let url = Self.privacySettings { openURL(url) }
                }
            } label: {
                HStack(spacing: Spacing.small) {
                    AppIcon(.calendar)
                    Text("Connect calendars")
                }
            }
            .buttonStyle(AppButtonStyle(isQuiet: true))
            .background(ColorRole.background.color, in: RoundedRectangle(cornerRadius: Radius.control))
            .help(CommandError.calendarAccess(access).localizedDescription)
            .accessibilityHint(CommandError.calendarAccess(access).localizedDescription)
            .padding(Spacing.medium)
        }
    }

    private static var privacySettings: URL? {
        #if os(macOS)
        URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Calendars")
        #else
        URL(string: UIApplication.openSettingsURLString)
        #endif
    }
}

extension Event {
    /// The Event's times, such as "9:00 – 10:00".
    var shownTimeSpan: String { "\(start.clockText()) – \(end.clockText())" }

    /// What shows when the pointer rests on the Event.
    func help(in calendar: CalendarInfo?) -> String {
        [shownTitle, isAllDay ? "All day" : shownTimeSpan, calendar?.title].compactMap(\.self).joined(separator: "\n")
    }
}

extension Collection<CalendarInfo> {
    /// The calendars new Events can go into, by title.
    var writableByTitle: [CalendarInfo] {
        filter(\.isWritable).sorted { $0.title.localizedLowercase < $1.title.localizedLowercase }
    }
}

/// The start for a new Event on `day`: the next full hour if `day` is today, otherwise 9:00.
func newEventStart(on day: Date, now: Date = Date()) -> Date {
    NewEvent.start(on: day, now: now, in: .current)
}

/// The field for the title of a new Event, in the place the Event will have. Return creates the Event and Esc does not;
/// to leave the field keeps what is typed.
struct NewEventTitle: View {
    @Bindable var model: CalendarModel
    @FocusState private var isFocused: Bool

    var body: some View {
        if model.newEvent?.isDragged == true {
            Text("New event")
        } else {
            TextField(
                "New event", text: $model.newEventTitle,
                prompt: Text("New event").foregroundStyle(ColorRole.textSecondary.color)
            )
            .textFieldStyle(.plain)
            .focused($isFocused)
            .onSubmit { _Concurrency.Task { await model.createNewEvent() } }
            .onKeyPress(.escape) {
                model.cancelNewEvent()
                return .handled
            }
            .onChange(of: isFocused) { wasFocused, _ in
                model.isTyping = isFocused
                if wasFocused, !isFocused { _Concurrency.Task { await model.leaveNewEvent() } }
            }
            .onDisappear { model.isTyping = false }
            .task { isFocused = true }
        }
    }
}
