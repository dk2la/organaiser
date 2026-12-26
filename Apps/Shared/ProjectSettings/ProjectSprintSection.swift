#if os(macOS)
import OrganaiserCore
import OrganaiserDesign
import SwiftUI

/// Whether a Project plans in sprints, and how they follow each other. Only on the Mac: the iPhone does not set up
/// sprints.
struct ProjectSprintSection: View {
    @State private var sprints: ProjectSprintsModel
    @State private var isConfirmingEnd = false

    init(project: Project, model: ProjectSettingsModel) {
        _sprints = State(initialValue: ProjectSprintsModel(model))
    }

    var body: some View {
        Section {
            Toggle(isOn: isOn) {
                Text("Plan in sprints")
                Text("""
                    Sprints follow each other by themselves. When one ends, its open Tasks go on to the next, except \
                    those in Backlog.
                    """)
            }
            .disabled(!sprints.isLoaded)
            if let settings = sprints.settings { rows(of: settings) }
        } header: {
            Text("Sprints")
        } footer: {
            if sprints.settings != nil {
                Text("A new length, start day or cooldown changes only sprints that have not started.")
            }
        }
        .task { await sprints.follow() }
        .confirmationDialog("End \(sprints.current?.name ?? "the sprint") now?", isPresented: $isConfirmingEnd) {
            Button("Switch Off Sprints", role: .destructive) { change { $0.isOn = false } }
        } message: {
            Text("""
                Switching sprints off ends the current one. The Tasks stay, and nothing shows their sprints any more. \
                Switched on again, the next sprint gets the open Tasks.
                """)
        }
    }

    @ViewBuilder
    private func rows(of settings: SprintSettings) -> some View {
        if let current = sprints.current { sprint("Current sprint", current) }
        if let next = sprints.next { sprint("Next sprint", next) }
        ChoiceRow("Length", valueName: Self.weeks(settings.weeks), selection: setting(settings.weeks, \.weeks)) {
            ForEach(SprintPlan.weeksAllowed, id: \.self) { Text(Self.weeks($0)).tag($0) }
        }
        ChoiceRow(
            "Starts on", valueName: settings.startDay.rawValue.capitalized,
            selection: setting(settings.startDay, \.startDay)
        ) {
            ForEach(Weekday.allCases, id: \.self) { Text($0.rawValue.capitalized).tag($0) }
        }
        ChoiceRow(
            "Cooldown between sprints", valueName: Self.weeks(settings.cooldownWeeks),
            selection: setting(settings.cooldownWeeks, \.cooldownWeeks)
        ) {
            ForEach(SprintPlan.cooldownAllowed, id: \.self) { Text(Self.weeks($0)).tag($0) }
        }
        ChoiceRow(
            "Upcoming sprints", explanation: "How many you can plan ahead.",
            valueName: String(settings.upcomingSprints),
            selection: setting(settings.upcomingSprints, \.upcomingSprints)
        ) {
            ForEach(SprintPlan.upcomingAllowed, id: \.self) { Text($0, format: .number).tag($0) }
        }
        Toggle(isOn: setting(settings.addsStarted, \.addsStarted)) {
            Text("Add started Tasks")
            Text("A Task without a sprint joins the current one when work on it starts.")
        }
        Toggle(isOn: setting(settings.addsCompleted, \.addsCompleted)) {
            Text("Add completed Tasks")
            Text("A Task without a sprint joins the current one when it is completed.")
        }
        if sprints.followsOtherTime(than: .current) {
            LabeledContent {
                Button("Use \(TimeZone.current.identifier)") {
                    _Concurrency.Task { await sprints.useTimeZoneOfUser() }
                }
            } label: {
                Text("Time zone")
                Text("Sprints start at midnight in \(settings.timeZone).")
            }
        }
    }

    private func sprint(_ title: String, _ sprint: Sprint) -> some View {
        LabeledContent(title) {
            Text("\(sprint.name), \(sprint.dates(in: .current))").monospacedDigit()
        }
    }

    private static func weeks(_ count: Int) -> String {
        switch count {
        case 0: "None"
        case 1: "1 week"
        default: "\(count) weeks"
        }
    }

    /// Switching off asks first while a sprint is running, because that ends it.
    private var isOn: Binding<Bool> {
        Binding {
            sprints.settings != nil
        } set: { new in
            if !new, sprints.current != nil { isConfirmingEnd = true } else { change { $0.isOn = new } }
        }
    }

    private func setting<Value: Equatable>(
        _ current: Value, _ field: WritableKeyPath<SetUpSprints, Value?>
    ) -> Binding<Value> {
        Binding {
            current
        } set: { new in
            if new != current { change { $0[keyPath: field] = new } }
        }
    }

    private func change(_ set: @escaping (inout SetUpSprints) -> Void) {
        _Concurrency.Task { await sprints.change(set) }
    }
}
#endif
