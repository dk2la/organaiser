import OrganaiserCore
import OrganaiserDesign
import SwiftUI

/// How an Event repeats: how often, on which weekdays and until when.
struct RecurrenceEditor: View {
    @Binding var draft: RecurrenceDraft

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.large) {
            Picker("Repeat", selection: $draft.choice) {
                Text("Never").tag(RecurrenceDraft.Choice.never)
                if draft.canBeCustom { Text("Custom (set in another app)").tag(RecurrenceDraft.Choice.custom) }
                ForEach(Recurrence.Frequency.allCases, id: \.self) { frequency in
                    Text(RecurrenceDraft.name(of: frequency)).tag(RecurrenceDraft.Choice.every(frequency))
                }
            }
            if case .every(let frequency) = draft.choice {
                Stepper(RecurrenceDraft.name(of: frequency, every: draft.interval), value: $draft.interval, in: 1...99)
                if frequency == .weekly { WeekdayPicker(draft: $draft) }
                Toggle("Ends", isOn: $draft.hasEnd)
                if draft.hasEnd {
                    DatePicker("On", selection: $draft.end, displayedComponents: .date)
                }
            }
        }
        .font(TextRole.callout.font)
        .foregroundStyle(ColorRole.text.color)
        .padding(Spacing.xLarge)
        .frame(width: 290, alignment: .leading)
        .presentationCompactAdaptation(.popover)
    }
}

/// Toggles for the days of the week a weekly Event happens on (Monday first; at least one stays on).
private struct WeekdayPicker: View {
    @Binding var draft: RecurrenceDraft

    var body: some View {
        HStack(spacing: Spacing.small) {
            ForEach(Weekday.allCases, id: \.self) { weekday in
                let isOn = draft.weekdays.contains(weekday)
                let style = SelectableChipStyle(isSelected: isOn, track: .chip)
                Button { draft.toggle(weekday) } label: {
                    Text(Calendar.current.veryShortWeekdaySymbols[weekday.calendarWeekday - 1])
                        .frame(width: SelectableChipStyle.circleDiameter, height: SelectableChipStyle.circleDiameter)
                        .background(style.fill, in: Circle())
                        .foregroundStyle(style.textColor.color)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Calendar.current.weekdaySymbols[weekday.calendarWeekday - 1])
                .accessibilityAddTraits(isOn ? .isSelected : [])
            }
        }
    }
}

extension View {
    /// Asks which occurrences of a recurring Event a change is for: this one, or it and all future ones.
    func asksAboutRecurringEvents(_ changes: EventChanges, isEnabled: Bool = true) -> some View {
        confirmationDialog(
            changes.question?.title ?? "",
            isPresented: Binding(
                get: { isEnabled && changes.question != nil }, set: { if !$0 { changes.cancel() } }),
            titleVisibility: .visible,
            presenting: changes.question
        ) { question in
            let role: ButtonRole? = question.isDeletion ? .destructive : nil
            if question.allowsThisOccurrence {
                Button("This Occurrence Only", role: role) { changes.answer(.thisOccurrence, to: question) }
            }
            Button("All Future Occurrences", role: role) { changes.answer(.futureOccurrences, to: question) }
            Button("Cancel", role: .cancel) { changes.cancel() }
        } message: { question in
            Text(question.allowsThisOccurrence
                ? "This is a recurring Event."
                : "This is a recurring Event. A change to how it repeats applies to all future occurrences.")
        }
    }
}
