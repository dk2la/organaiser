import OrganaiserCore
import OrganaiserDesign
import SwiftUI

/// The "Repeat" choice of the Event editor.
enum RepeatChoice: Hashable {
    case never
    /// A rule set in another app that Organaiser cannot show; kept unless the user picks another one.
    case custom
    case every(Recurrence.Frequency)
}

extension Recurrence.Frequency {
    var repeatTitle: String {
        switch self {
        case .daily: "Every Day"
        case .weekly: "Every Week"
        case .monthly: "Every Month"
        case .yearly: "Every Year"
        }
    }

    /// "day", "week", … for "Every 2 weeks".
    var unit: String {
        switch self {
        case .daily: "day"
        case .weekly: "week"
        case .monthly: "month"
        case .yearly: "year"
        }
    }
}

extension Weekday {
    /// The weekday of `date` in the user's calendar.
    init(of date: Date) {
        self = Weekday(calendarWeekday: Calendar.current.component(.weekday, from: date)) ?? .monday
    }

    /// A one-letter label, e.g. "M".
    var initial: String {
        Calendar.current.veryShortWeekdaySymbols[calendarWeekday - 1]
    }

    var name: String {
        Calendar.current.weekdaySymbols[calendarWeekday - 1]
    }
}

extension Recurrence {
    /// The same rule written the way the editor compares rules: weekly on just the start's weekday is
    /// the same as weekly without chosen weekdays.
    func normalized(startingAt start: Date) -> Recurrence {
        var result = self
        if weekdays == [Weekday(of: start)] { result.weekdays = nil }
        return result
    }
}

/// The repeat settings of the Event editor: how often, on which weekdays and until when.
struct RecurrenceSection: View {
    @Binding var form: EventForm

    var body: some View {
        Section {
            Picker("Repeat", selection: $form.repeatChoice) {
                Text("Never").tag(RepeatChoice.never)
                if form.event?.isRecurring == true && form.event?.recurrence == nil {
                    Text("Custom (set in another app)").tag(RepeatChoice.custom)
                }
                ForEach(Recurrence.Frequency.allCases, id: \.self) { frequency in
                    Text(frequency.repeatTitle).tag(RepeatChoice.every(frequency))
                }
            }
            if case .every(let frequency) = form.repeatChoice {
                Stepper(value: $form.interval, in: 1...99) {
                    Text(form.interval == 1 ? "Every \(frequency.unit)" : "Every \(form.interval) \(frequency.unit)s")
                }
                if frequency == .weekly {
                    WeekdayPicker(selection: $form.weekdays)
                }
                Toggle("End repeat", isOn: $form.hasRepeatEnd)
                if form.hasRepeatEnd {
                    DatePicker("End date", selection: $form.repeatEnd, in: form.start..., displayedComponents: .date)
                }
            }
        } header: {
            SectionHeader("Repeat")
        }
    }
}

/// Toggles for the days of the week a weekly Event happens on (Monday first; at least one stays on).
private struct WeekdayPicker: View {
    @Binding var selection: Set<Weekday>

    var body: some View {
        HStack(spacing: Spacing.small) {
            ForEach(Weekday.allCases, id: \.self) { weekday in
                let isOn = selection.contains(weekday)
                let style = SelectableChipStyle(isSelected: isOn, track: .chip)
                Button {
                    if isOn {
                        if selection.count > 1 { selection.remove(weekday) }
                    } else {
                        selection.insert(weekday)
                    }
                } label: {
                    Text(weekday.initial)
                        .frame(width: SelectableChipStyle.circleDiameter, height: SelectableChipStyle.circleDiameter)
                        .background(style.fill, in: Circle())
                        .foregroundStyle(style.textColor.color)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(weekday.name)
                .accessibilityAddTraits(isOn ? .isSelected : [])
            }
        }
    }
}

extension View {
    /// Asks whether a change to an occurrence of a recurring Event applies to this occurrence only or to
    /// all future ones, while `item` is set. `allowsThisOccurrence` false offers only all future ones
    /// (e.g. when the change is to how the Event repeats).
    func recurrenceSpanDialog<Item>(
        _ title: String,
        presenting item: Binding<Item?>,
        role: ButtonRole? = nil,
        allowsThisOccurrence: Bool = true,
        action: @escaping (Item, RecurrenceSpan) -> Void
    ) -> some View {
        confirmationDialog(
            title,
            isPresented: Binding(get: { item.wrappedValue != nil }, set: { if !$0 { item.wrappedValue = nil } }),
            titleVisibility: .visible,
            presenting: item.wrappedValue
        ) { value in
            if allowsThisOccurrence {
                Button("This Occurrence Only", role: role) { action(value, .thisOccurrence) }
            }
            Button("All Future Occurrences", role: role) { action(value, .futureOccurrences) }
            Button("Cancel", role: .cancel) {}
        } message: { _ in
            Text(allowsThisOccurrence
                ? "This is a recurring Event."
                : "This is a recurring Event. A change to how it repeats applies to all future occurrences.")
        }
    }
}
