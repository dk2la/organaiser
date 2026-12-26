import OrganaiserCore
import OrganaiserDesign
import SwiftUI

/// Asks for a calendar and a time, then creates an Event for the Task (`ScheduleTask`).
struct ScheduleTaskView: View {
    /// The Task's title, which the Event gets.
    let title: String
    let calendars: [CalendarInfo]
    /// Why there is no calendar to choose, if so.
    var message: String?
    /// Creates the Event in this calendar from start to end. Returns the error message, or nil when it did.
    let schedule: (CalendarInfo.ID, Date, Date) async -> String?
    @State private var calendarID = ""
    @State private var start = newEventStart(on: Date())
    @State private var end = newEventStart(on: Date()).addingTimeInterval(3600)
    @State private var errorMessage: String?
    @State private var isWorking = false
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        FormPanel(
            "Schedule Task", confirm: "Schedule", isReady: !calendarID.isEmpty && !isWorking, cancel: { dismiss() },
            action: create, content: { rows }
        )
        .disabled(isWorking)
        #if os(macOS)
        .frame(minWidth: 380, minHeight: 300)
        #endif
        .onAppear {
            if calendarID.isEmpty { calendarID = calendars.writableByTitle.first?.id ?? "" }
        }
    }

    @ViewBuilder private var rows: some View {
        Text(title)
        ChoiceRow("Calendar", valueName: calendarName, selection: $calendarID) {
            ForEach(calendars.writableByTitle) { Text($0.title).tag($0.id) }
        }
        DatePicker("Starts", selection: $start)
            .onChange(of: start) { oldValue, newValue in
                end = end.addingTimeInterval(newValue.timeIntervalSince(oldValue))
            }
        DatePicker("Ends", selection: $end, in: start...)
        if let errorMessage = errorMessage ?? message {
            Text(errorMessage).foregroundStyle(ColorRole.danger.color)
        }
    }

    private var calendarName: String { calendars.first { $0.id == calendarID }?.title ?? "None" }

    private func create() {
        isWorking = true
        _Concurrency.Task {
            defer { isWorking = false }
            errorMessage = await schedule(calendarID, start, end)
            if errorMessage == nil { dismiss() }
        }
    }
}
