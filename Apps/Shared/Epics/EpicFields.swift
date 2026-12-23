import OrganaiserCore
import OrganaiserDesign
import SwiftUI

/// The state, the priority and the days of an epic, each a button that opens its menu, and its progress. A field that
/// is not set reads as what a click does.
struct EpicFields: View {
    let model: EpicPageModel
    /// One below the other beside the text, or side by side below the name.
    let isBesideText: Bool

    var body: some View {
        if let details = model.details {
            #if os(macOS)
            layout {
                fields(details)
                progress(details)
            }
            // The buttons line up with the text they stand above.
            .padding(.leading, isBesideText ? 0 : -Spacing.medium)
            #else
            VStack(alignment: .leading, spacing: Spacing.medium) {
                WrappingLayout(spacing: Spacing.medium, lineSpacing: 0) { fields(details) }
                if let progress = details.progress { EpicProgress(content: ProgressContent(progress)) }
            }
            #endif
        }
    }

    #if os(macOS)
    private var layout: AnyLayout {
        isBesideText
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: Spacing.tiny))
            : AnyLayout(WrappingLayout(spacing: Spacing.tiny))
    }

    @ViewBuilder
    private func progress(_ details: EpicDetails) -> some View {
        if let progress = details.progress {
            EpicProgress(content: ProgressContent(progress))
                .frame(maxWidth: isBesideText ? .infinity : 180)
                .padding(.horizontal, Spacing.medium)
                .padding(.top, isBesideText ? Spacing.large : Spacing.small)
        }
    }
    #endif

    @ViewBuilder
    private func fields(_ details: EpicDetails) -> some View {
        state(details.epic)
        priority(details.epic)
        day("start day", icon: "play", details.epic.startDay, isClosed: true) {
            await model.set(startDay: $0)
        }
        day("target day", icon: "flag", details.epic.targetDay, isClosed: details.epic.state.isClosed) {
            await model.set(targetDay: $0)
        }
    }

    private func state(_ epic: Epic) -> some View {
        Menu {
            Picker("State", selection: Binding { epic.state } set: { new in
                _Concurrency.Task { await model.set(state: new) }
            }) {
                ForEach(EpicState.allCases, id: \.self) { Text($0.name).tag($0) }
            }
            .pickerStyle(.inline)
            .labelsHidden()
        } label: {
            TrackerActionLabel(epic.state.name, icon: .status(StatusMark(epic: epic.state)))
        }
        .trackerMenu()
        .help("State")
        .accessibilityLabel("State: \(epic.state.name)")
    }

    private func priority(_ epic: Epic) -> some View {
        Menu {
            Picker("Priority", selection: Binding { epic.priority } set: { new in
                _Concurrency.Task { await model.set(priority: new) }
            }) {
                Text("No priority").tag(Priority?.none)
                ForEach(Priority.allCases.reversed(), id: \.self) { Text($0.name).tag(Optional($0)) }
            }
            .pickerStyle(.inline)
            .labelsHidden()
        } label: {
            TrackerActionLabel(
                epic.priority?.name ?? "Set priority", icon: .priority(PriorityGlyph(epic.priority)),
                color: epic.priority == nil ? .trackerTextSecondary : .text)
        }
        .trackerMenu()
        .help("Priority")
        .accessibilityLabel("Priority: \(epic.priority?.name ?? "none")")
    }

    private func day(
        _ name: String, icon: String, _ day: Day?, isClosed: Bool, set: @escaping (Day?) async -> Void
    ) -> some View {
        DayButton(name: name, icon: icon, day: day, isClosed: isClosed, commands: model.commands, set: set)
    }
}

/// How much of the epic is completed: a bar with the numbers.
private struct EpicProgress: View {
    let content: ProgressContent

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.small) {
            HStack {
                Text(content.text)
                Spacer(minLength: Spacing.medium)
                Text(content.percent())
            }
            .font(TrackerMetrics.current.valueFont.font)
            .monospacedDigit()
            .foregroundStyle(ColorRole.trackerTextSecondary.color)
            ProgressBar(content)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(content.spoken)
    }
}

/// A day with the menu that sets it: near days, any date in words, and a calendar.
struct DayButton: View {
    /// In the middle of a sentence, e.g. "target day".
    let name: String
    let icon: String
    let day: Day?
    /// Whether a day that is near or past is nothing to point out.
    let isClosed: Bool
    let commands: CommandLayer
    let set: (Day?) async -> Void
    @State private var menu: PropertyMenuModel?

    var body: some View {
        let days = RelativeDays.current()
        let urgency = day.map { DeadlineUrgency(deadline: $0, today: days.today, isClosed: isClosed) } ?? .later
        let color: ColorRole = day == nil ? .trackerTextSecondary : urgency == .later ? .text : urgency.color
        Button { menu = .day(named: name, commands: commands, current: day) } label: {
            TrackerActionLabel(
                day.map(days.short) ?? "Set \(name)", icon: .symbol(icon), color: color,
                iconColor: urgency == .later ? .trackerTextSecondary : urgency.color)
        }
        .epicFieldStyle(isOpen: menu != nil)
        .choosesDay(menu: $menu, set: set)
        .help(name.prefix(1).uppercased() + name.dropFirst())
        .accessibilityLabel("\(name): \(day.map(days.spoken) ?? "none")")
    }
}

extension View {
    /// Shows `menu`, which sets a day, next to this view while it is there.
    func choosesDay(menu: Binding<PropertyMenuModel?>, set: @escaping (Day?) async -> Void) -> some View {
        func choose(_ choice: PropertyChoice) {
            menu.wrappedValue = nil
            if case .day(let day) = choice { _Concurrency.Task { await set(day) } }
        }
        #if os(macOS)
        return popover(
            isPresented: Binding { menu.wrappedValue != nil } set: { if !$0 { menu.wrappedValue = nil } }
        ) {
            if let model = menu.wrappedValue { PropertyMenu(model, onChoose: choose) }
        }
        #else
        return sheet(item: menu) { PropertySheet($0, onChoose: choose) }
        #endif
    }

    /// A button of a page: on the iPhone a thin frame shows that it can be tapped.
    @ViewBuilder
    func epicFieldStyle(isOpen: Bool = false) -> some View {
        #if os(macOS)
        buttonStyle(TrackerButtonStyle(isOpen: isOpen))
        #else
        buttonStyle(TrackerChipButtonStyle())
        #endif
    }

    /// A menu that looks like the other buttons of a page.
    fileprivate func trackerMenu() -> some View {
        menuStyle(.button)
            .epicFieldStyle()
            .menuIndicator(.hidden)
            .fixedSize()
    }
}
