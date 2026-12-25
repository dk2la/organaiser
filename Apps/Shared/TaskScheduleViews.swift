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
        NavigationStack {
            Form {
                Text(title)
                    .font(TextRole.headline.font)
                Picker("Calendar", selection: $calendarID) {
                    ForEach(calendars.writableByTitle) { calendar in
                        Label {
                            Text(calendar.title)
                        } icon: {
                            Image(systemName: "circle.fill").foregroundStyle(Color.calendar(calendar.color))
                        }
                        .tag(calendar.id)
                    }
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
            .formStyle(.grouped)
            .disabled(isWorking)
            .navigationTitle("Schedule Task")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Schedule") {
                        isWorking = true
                        _Concurrency.Task {
                            defer { isWorking = false }
                            errorMessage = await schedule(calendarID, start, end)
                            if errorMessage == nil { dismiss() }
                        }
                    }
                    .disabled(calendarID.isEmpty)
                }
            }
        }
        #if os(macOS)
        .frame(minWidth: 380, minHeight: 300)
        #endif
        .onAppear {
            if calendarID.isEmpty { calendarID = calendars.writableByTitle.first?.id ?? "" }
        }
    }
}
