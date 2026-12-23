import Foundation
import Observation

/// What an entry of a property menu stands for. nil removes the value.
public enum PropertyChoice: Hashable, Sendable {
    case status(Status)
    /// For Tasks of several Projects, whose Statuses differ: each gets the first of its own in the category.
    case category(StatusCategory)
    case priority(Priority?)
    case estimate(EstimateValue?)
    /// Puts the label on the Task or takes it off. The menu stays open for more.
    case label(TaskLabel, isOn: Bool)
    case agent(String?)
    case project(Project?)
    /// In the epic but in none of its milestones.
    case epic(EpicSummary?)
    /// Also brings its epic.
    case milestone(MilestoneSummary)
    case sprint(Sprint?)
    case day(Day?)
    /// Goes on to the values of this property ("Add").
    case property(EditableProperty)
    /// Goes on to scheduling the Task ("Add").
    case schedule
}

/// A menu that sets one property of a Task, or picks the property to set. It filters while typing and works with
/// the keyboard alone: arrows move the highlight, Return chooses. It changes nothing itself: whoever shows it
/// applies the choice, to one Task, to several or to a Task that is still being written.
@MainActor
@Observable
public final class PropertyMenuModel: Identifiable {
    public struct Entry: Hashable, Sendable, Identifiable {
        public fileprivate(set) var choice: PropertyChoice
        public var name: String
        /// A Project key, the date of "Tomorrow", or a shortcut.
        public var detail: String?
        /// Whether the Task has this value now.
        public var isCurrent = false
        /// What else finds the entry.
        fileprivate var otherWords: [String] = []

        public var id: String {
            switch choice {
            case .status(let status): "status:\(status.id)"
            case .category(let category): "category:\(category.rawValue)"
            case .priority(let priority): "priority:\(priority?.rawValue ?? "")"
            case .estimate(let value): "estimate:\(value.map { String($0.points) } ?? "")"
            case .label(let label, _): "label:\(label.id)"
            case .agent(let name): "agent:\(name ?? "")"
            case .project(let project): "project:\(project?.id.uuidString ?? "")"
            case .epic(let epic): "epic:\(epic?.id.uuidString ?? "")"
            case .milestone(let milestone): "milestone:\(milestone.id)"
            case .sprint(let sprint): "sprint:\(sprint?.id.uuidString ?? "")"
            case .day(let day): "day:\(day?.description ?? "")"
            case .property(let property): "property:\(property.rawValue)"
            case .schedule: "schedule"
            }
        }
    }

    /// What the menu sets, e.g. "Deadline": the heading of a sheet.
    public let title: String
    /// The grey text of the empty field, e.g. "Set Deadline…".
    public internal(set) var prompt: String
    /// Whether the entries are days, so that the menu can also offer a calendar.
    public let isDate: Bool
    /// What the user typed.
    public var text = "" {
        didSet { if text != oldValue { textChanged() } }
    }

    private var fixedEntries: [Entry]
    /// Days to offer: near ones while the text is empty, otherwise what the text can mean.
    private var dayEntries: [Entry] = []
    private var highlight = MenuHighlight<Entry.ID>()
    @ObservationIgnored private let commands: CommandLayer?
    /// The day the Task has now, in a menu of days.
    @ObservationIgnored public let currentDay: Day?
    @ObservationIgnored private var reading: _Concurrency.Task<Void, Never>?

    /// A short text can mean more days than anyone wants to read.
    private static let mostDays = 5

    private init(
        title: String, prompt: String, entries: [Entry], days commands: CommandLayer? = nil, currentDay: Day? = nil
    ) {
        self.title = title
        self.prompt = prompt
        self.commands = commands
        self.currentDay = currentDay
        isDate = commands != nil
        fixedEntries = entries
        textChanged()
    }

    /// Whether a field to type in is worth its room where there is no keyboard: a few values are found by looking.
    public var offersSearch: Bool { isDate || fixedEntries.count > Self.mostEntriesWithoutSearch }

    private static let mostEntriesWithoutSearch = 8

    /// Whether the Task can have several of the values, so that the menu stays open and needs a way to finish.
    public var takesSeveral: Bool {
        fixedEntries.contains { if case .label = $0.choice { true } else { false } }
    }

    /// Every Status of the menu, whatever is typed: the icon of a Started one depends on the others.
    public var statuses: [Status] {
        fixedEntries.compactMap { if case .status(let status) = $0.choice { status } else { nil } }
    }

    // MARK: Typing, moving and choosing

    /// The entries that fit the text, best first.
    public var entries: [Entry] {
        dayEntries + MenuSearch(text).matches(fixedEntries, name: \.name, others: \.otherWords)
    }

    /// The first entry, or the current value while nothing is typed, until the user moves it.
    public var highlightedID: Entry.ID? { highlight.id(in: entries.map(\.id)) }

    /// Highlights the entry the pointer is over.
    public func highlight(_ id: Entry.ID) { highlight.set(id) }

    public func moveHighlight(by step: Int) { highlight.move(by: step, in: entries.map(\.id)) }

    /// Return: the highlighted entry, for all of the text typed so far; nil when nothing fits it.
    public func chooseHighlighted() async -> PropertyChoice? {
        await settle()
        return entries.first { $0.id == highlightedID }?.choice
    }

    /// Call it with every choice made here. When the Task can have several of the values, the menu then stays open
    /// and this marks the entry and empties the field for the next one. Returns whether to keep the menu open.
    @discardableResult
    public func keepsOpen(after choice: PropertyChoice) -> Bool {
        guard case .label(let label, let isOn) = choice,
              let index = fixedEntries.firstIndex(where: { $0.choice == choice }) else { return false }
        fixedEntries[index].choice = .label(label, isOn: !isOn)
        fixedEntries[index].isCurrent = isOn
        text = ""
        highlight.set(fixedEntries[index].id)
        return true
    }

    /// Waits until the days for the typed text are there.
    public func settle() async {
        while let reading {
            await reading.value
            if reading == self.reading { return }
        }
    }

    private func textChanged() {
        let isEmpty = MenuSearch(text).isEmpty
        highlight.set(isEmpty ? (fixedEntries.first(where: \.isCurrent)?.id ?? currentDay.map(Self.id)) : nil)
        guard let commands else { return }
        let text = text
        reading?.cancel()
        reading = _Concurrency.Task { [weak self] in
            let days = isEmpty ? await Self.nearDays(commands) : await Self.days(text, commands)
            guard let self, self.text == text else { return }
            dayEntries = days.map { entry in
                var entry = entry
                entry.isCurrent = currentDay != nil && entry.choice == .day(currentDay)
                return entry
            }
        }
    }

    private static func id(of day: Day) -> Entry.ID { Entry(choice: .day(day), name: "").id }

    // MARK: Days

    private static func nearDays(_ commands: CommandLayer) async -> [Entry] {
        let names = [
            ("Today", "today"), ("Tomorrow", "tomorrow"), ("End of this week", "end of week"),
            ("Next week", "next week"), ("In two weeks", "in 2 weeks")
        ]
        var entries: [Entry] = []
        for (name, text) in names {
            guard var entry = await days(text, commands).first,
                  !entries.contains(where: { $0.id == entry.id }) else { continue }
            entry.detail = entry.detail ?? entry.name
            entry.name = name
            entries.append(entry)
        }
        return entries
    }

    private static func days(_ text: String, _ commands: CommandLayer) async -> [Entry] {
        guard let found = await dates(in: text, commands),
              let today = try? await commands.execute(ReadDate(text: "today"), as: .user).first?.day else { return [] }
        return found.prefix(mostDays).map { match in
            let date = match.day.name(today: today, in: commands.locale)
            return Entry(choice: .day(match.day), name: match.label, detail: date == match.label ? nil : date)
        }
    }
}

extension PropertyMenuModel {
    /// Of a text typed with the Russian layout, what its keys type on a US keyboard counts only when the text itself
    /// is no date: dates are read in Russian too.
    private static func dates(in text: String, _ commands: CommandLayer) async -> [DateMatch]? {
        var found: [DateMatch]?
        for reading in TypedText.readings(of: text) where found?.isEmpty ?? true {
            found = try? await commands.execute(ReadDate(text: reading), as: .user)
        }
        return found
    }
}

// MARK: - The menus

extension PropertyMenuModel {
    /// - Parameters:
    ///   - statuses: the Statuses of the Task's own set, in order.
    ///   - current: shown too when it is not among them. Duplicate is a Status nobody chooses, but the menu of a
    ///     duplicate shows that the Task is in it.
    public static func status(_ statuses: [Status], withCurrent current: Status?) -> PropertyMenuModel {
        let isListed = statuses.contains { $0.id == current?.id }
        return .status(isListed ? statuses : statuses + [current].compactMap(\.self), current: current)
    }

    /// - Parameter statuses: the Statuses of the Task's own set, in order.
    public static func status(_ statuses: [Status], current: Status?) -> PropertyMenuModel {
        PropertyMenuModel(
            title: EditableProperty.status.name, prompt: AppAction.changeStatus.title,
            entries: statuses.map { Entry(choice: .status($0), name: $0.name, isCurrent: $0.id == current?.id) })
    }

    /// - Parameter current: the category all the Tasks are in, if there is one.
    static func category(current: StatusCategory?) -> PropertyMenuModel {
        PropertyMenuModel(
            title: EditableProperty.status.name, prompt: AppAction.changeStatus.title,
            entries: StatusCategory.allCases.map {
                Entry(choice: .category($0), name: $0.name, isCurrent: $0 == current)
            })
    }

    public static func priority(current: Priority?) -> PropertyMenuModel {
        priority(values: [current])
    }

    /// - Parameter values: those the Tasks have; one is marked only when all have it.
    static func priority(values: Set<Priority?>) -> PropertyMenuModel {
        let choices: [Priority?] = [nil] + Priority.allCases.reversed()
        return PropertyMenuModel(
            title: EditableProperty.priority.name, prompt: AppAction.setPriority.title,
            entries: choices.map {
                Entry(choice: .priority($0), name: $0?.name ?? "No priority", isCurrent: values == [$0])
            })
    }

    /// - Parameter values: those the Project offers. One it no longer offers shows while the Task has it.
    public static func estimate(_ values: [EstimateValue], current: EstimateValue?) -> PropertyMenuModel {
        estimate(values, current: [current])
    }

    /// - Parameter current: those the Tasks have; one is marked only when all have it.
    static func estimate(_ values: [EstimateValue], current: Set<EstimateValue?>) -> PropertyMenuModel {
        let shared = current.count == 1 ? current.first ?? nil : nil
        let isOffered = values.contains { $0.points == shared?.points }
        let all = (values + (isOffered ? [] : [shared].compactMap(\.self))).sorted { $0.points < $1.points }
        return PropertyMenuModel(
            title: EditableProperty.estimate.name, prompt: AppAction.setEstimate.title,
            entries: ([nil] + all.map(Optional.some)).map { value in
                Entry(
                    choice: .estimate(value), name: value?.inWords ?? "No estimate",
                    isCurrent: current.count == 1 && value?.points == shared?.points)
            })
    }

    /// - Parameter labels: those the Task can have. All it has can be chosen together.
    public static func labels(_ labels: [TaskLabel], current: [TaskLabel]) -> PropertyMenuModel {
        let current = Set(current.map(\.id))
        return PropertyMenuModel(
            title: EditableProperty.labels.name, prompt: AppAction.setLabels.title,
            entries: labels.map {
                let isOn = current.contains($0.id)
                return Entry(choice: .label($0, isOn: !isOn), name: $0.name, isCurrent: isOn)
            })
    }

    /// - Parameter names: the Agents Organaiser knows.
    public static func agent(_ names: [String], current: String?) -> PropertyMenuModel {
        agent(names, values: [current])
    }

    static func agent(_ names: [String], values: Set<String?>) -> PropertyMenuModel {
        let choices: [String?] = [nil] + names
        return PropertyMenuModel(
            title: EditableProperty.agent.name, prompt: AppAction.setAgent.title,
            entries: choices.map { Entry(choice: .agent($0), name: $0 ?? "No Agent", isCurrent: values == [$0]) })
    }

    /// The epics, each with its milestones below it.
    /// - Parameter epics: those of the Task's Project. Closed ones are offered only while a Task is in them.
    public static func epic(
        _ epics: [EpicSummary], milestones: [MilestoneSummary] = [], current: EpicSummary?,
        milestone: MilestoneSummary? = nil
    ) -> PropertyMenuModel {
        epic(epics, milestones: milestones, values: [EpicPlace(epic: current?.id, milestone: milestone?.id)])
    }

    /// Where a Task is among the epics of its Project.
    struct EpicPlace: Hashable {
        var epic: Epic.ID?
        var milestone: Milestone.ID?
    }

    static func epic(
        _ epics: [EpicSummary], milestones: [MilestoneSummary], values: Set<EpicPlace>
    ) -> PropertyMenuModel {
        let open = epics.filter { epic in !epic.state.isClosed || values.contains { $0.epic == epic.id } }
        let entries = open.flatMap { epic in
            [Entry(choice: .epic(epic), name: epic.name, isCurrent: values == [EpicPlace(epic: epic.id)])]
                + milestones.filter { $0.epicID == epic.id }.map {
                    Entry(
                        choice: .milestone($0), name: $0.name, detail: epic.name,
                        isCurrent: values == [EpicPlace(epic: epic.id, milestone: $0.id)])
                }
        }
        return PropertyMenuModel(
            title: EditableProperty.epic.name, prompt: AppAction.setEpic.title,
            entries: [Entry(choice: .epic(nil), name: "No epic", isCurrent: values == [EpicPlace()])] + entries)
    }

    /// - Parameter sprints: those of the Task's Project. Past ones are offered only while a Task is in them.
    /// - Parameter locale: how the user writes dates.
    public static func sprint(_ sprints: [Sprint], current: Sprint?, in locale: Locale) -> PropertyMenuModel {
        sprint(sprints, values: [current?.id], in: locale)
    }

    static func sprint(_ sprints: [Sprint], values: Set<Sprint.ID?>, in locale: Locale) -> PropertyMenuModel {
        let choices: [Sprint?] = [nil] + sprints.filter { $0.phase != .past || values.contains($0.id) }
        let next = sprints.first { $0.phase == .upcoming }?.id
        return PropertyMenuModel(
            title: EditableProperty.sprint.name, prompt: AppAction.setSprint.title,
            entries: choices.map { sprint in
                Entry(
                    choice: .sprint(sprint), name: sprint?.name ?? "No sprint",
                    detail: sprint?.phase == .current ? sprint?.nextDate(in: locale) : sprint?.dates(in: locale),
                    isCurrent: values == [sprint?.id],
                    otherWords: sprint?.phase == .current ? ["Current"] : sprint?.id == next ? ["Next"] : [])
            })
    }

    public static func project(_ projects: [Project], current: Project?) -> PropertyMenuModel {
        project(projects, values: [current?.id])
    }

    static func project(_ projects: [Project], values: Set<Project.ID?>) -> PropertyMenuModel {
        let choices: [Project?] = [nil] + projects
        return PropertyMenuModel(
            title: EditableProperty.project.name, prompt: AppAction.moveToProject.title,
            entries: choices.map {
                Entry(
                    choice: .project($0), name: $0?.name ?? "No Project", detail: $0?.key,
                    isCurrent: values == [$0?.id], otherWords: $0.map { [$0.key] } ?? [])
            })
    }

    /// The Deadline or the Planned date: near days, any date in words, and removing the one that is set.
    public static func day(
        _ property: EditableProperty, commands: CommandLayer, current: Day?
    ) -> PropertyMenuModel {
        day(property, commands: commands, values: [current])
    }

    /// A day that is no property of a Task, such as the target day of an epic.
    /// - Parameter name: how the menu calls it, e.g. "target day".
    public static func day(named name: String, commands: CommandLayer, current: Day?) -> PropertyMenuModel {
        PropertyMenuModel(
            title: name.prefix(1).uppercased() + name.dropFirst(), prompt: "Set \(name)…",
            entries: current == nil ? [] : [Entry(choice: .day(nil), name: "Remove \(name)")],
            days: commands, currentDay: current)
    }

    static func day(
        _ property: EditableProperty, commands: CommandLayer, values: Set<Day?>
    ) -> PropertyMenuModel {
        PropertyMenuModel(
            title: property.name, prompt: property.action.title,
            entries: values == [nil] ? [] : [Entry(choice: .day(nil), name: "Remove \(property.name)")],
            days: commands, currentDay: values.count == 1 ? values.first ?? nil : nil)
    }

    /// "Add": the properties that are not set yet, then scheduling.
    public static func add(_ properties: [EditableProperty]) -> PropertyMenuModel {
        PropertyMenuModel(
            title: "Add", prompt: "Add…",
            entries: properties.map {
                Entry(choice: .property($0), name: $0.name, detail: $0.action.readableKeys.first)
            } + [Entry(choice: .schedule, name: "Schedule…")])
    }
}
