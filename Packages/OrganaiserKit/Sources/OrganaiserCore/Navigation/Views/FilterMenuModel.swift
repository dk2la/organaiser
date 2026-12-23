import Foundation
import Observation

/// What an entry of the filter menu stands for.
enum FilterMenuChoice: Hashable {
    case property(TaskProperty)
    case filterOperator(FilterOperator)
    case value(String, TaskProperty)
    /// Tasks without a value, e.g. "No priority".
    case noValue
}

/// The menu that adds a filter or edits one part of it. It filters while typing and works with the keyboard
/// alone: arrows move the highlight, Return chooses, Backspace in the empty field goes back, Esc closes.
@MainActor
@Observable
public final class FilterMenuModel {
    /// What the menu asks for.
    public enum Step: Hashable, Sendable {
        /// The property of a new filter. Typing also finds values, so "high" gives "Priority is High" at once.
        case add
        case property(FilterSentence.ID)
        case filterOperator(FilterSentence.ID)
        case values(FilterSentence.ID)
    }

    /// One line of the menu.
    public struct Entry: Hashable, Sendable, Identifiable {
        let choice: FilterMenuChoice
        public var name: String
        public var detail: String?
        public var icon: PropertyIcon?
        public var isSelected = false

        public var id: String {
            switch choice {
            case .property(let property): "property:\(property.rawValue)"
            case .filterOperator(let filterOperator): "operator:\(filterOperator.rawValue)"
            case .value(let value, let property): "value:\(property.rawValue):\(value)"
            case .noValue: "none"
            }
        }
    }

    private let options: ViewOptionsModel
    /// nil while the menu is closed.
    public private(set) var step: Step?
    /// What the user typed. Change it with `type(_:)`.
    public private(set) var text = ""
    /// The days `text` can mean.
    private var days: [Day] = []
    private var highlight = MenuHighlight<Entry.ID>()
    /// Whether the values were reached from `add`, so that going back leads there.
    private var isAdding = false

    public init(options: ViewOptionsModel) {
        self.options = options
    }

    // MARK: Opening and closing

    /// Opens the menu, e.g. at `.add` for the shortcut `F` or at a part of a condition that was clicked.
    public func open(_ step: Step) {
        options.finishEditing()
        isAdding = step == .add
        go(to: step)
    }

    /// Closes the menu. A condition that got no value goes away.
    public func close() {
        go(to: nil)
        options.finishEditing()
    }

    /// Goes back from the values of a new filter to its property. Returns whether there was a way back.
    @discardableResult
    public func back() -> Bool {
        guard isAdding, case .values = step else { return false }
        options.finishEditing()
        go(to: .add)
        return true
    }

    // MARK: Typing and moving

    /// Filters the menu. In a menu of days it also reads the text as a date, which is why it waits.
    public func type(_ text: String) async {
        self.text = text
        highlight.set(nil)
        days = []
        guard case .values(let id) = step, let info = info(of: id), info.kind == .day else { return }
        let found = try? await options.commands.execute(ReadDate(text: text), as: .user)
        // The user may have typed on, or closed the menu, meanwhile.
        guard self.text == text, step == .values(id) else { return }
        days = (found ?? []).map(\.day)
    }

    public var highlightedID: Entry.ID? { highlight.id(in: entries.map(\.id)) }

    /// Highlights the entry the pointer is over.
    public func highlight(_ id: Entry.ID) { highlight.set(id) }

    public func moveHighlight(by step: Int) { highlight.move(by: step, in: entries.map(\.id)) }

    // MARK: Choosing

    /// Return: chooses the highlighted entry.
    public func chooseHighlighted() {
        if let entry = entries.first(where: { $0.id == highlightedID }) { choose(entry) }
    }

    /// Chooses an entry. The menu goes on to the values if one is missing, stays open for more where there can be
    /// several, and closes otherwise.
    public func choose(_ entry: Entry) {
        guard let step else { return }
        switch (step, entry.choice) {
        case (.add, .property(let property)):
            if let id = options.addCondition(on: property) { go(to: .values(id)) }
        case (.add, .value(let value, let property)):
            add(value, of: property)
        case (.property(let id), .property(let property)):
            options.setProperty(property, for: id)
            finish(id)
        case (.filterOperator(let id), .filterOperator(let filterOperator)):
            options.setOperator(filterOperator, for: id)
            finish(id)
        case (.values(let id), .value(let value, _)):
            highlight.set(entry.id)
            toggle(value, for: id)
        case (.values(let id), .noValue):
            options.toggleNoValue(for: id)
            close()
        default:
            break
        }
    }

    private func add(_ value: String, of property: TaskProperty) {
        // The condition may have the value already.
        if let id = options.addCondition(on: property), !options.selected(value, in: id) {
            options.toggle(value, for: id)
        }
        close()
    }

    private func toggle(_ value: String, for id: FilterSentence.ID) {
        let chosen = highlightedID
        options.toggle(value, for: id)
        guard options.condition(id)?.operator.known?.valueCount != .one else { return close() }
        text = ""
        days = []
        highlight.set(chosen)
    }

    // MARK: Entries

    /// The entries that fit the text, best first.
    public var entries: [Entry] {
        switch step {
        case nil: []
        case .add: propertyEntries(selected: nil) + (isTextEmpty ? [] : foundValues)
        case .property(let id): propertyEntries(selected: options.condition(id)?.property.known)
        case .filterOperator(let id): operatorEntries(of: id)
        case .values(let id): valueEntries(of: id)
        }
    }

    private var isTextEmpty: Bool { MenuSearch(text).isEmpty }

    private var properties: [TaskPropertyInfo] { options.properties?.properties.filter(\.isWorthFiltering) ?? [] }

    private func propertyEntries(selected: TaskProperty?) -> [Entry] {
        MenuSearch(text).matches(properties, name: \.name).map {
            Entry(
                choice: .property($0.property), name: $0.name, icon: .property($0.property),
                isSelected: $0.property == selected)
        }
    }

    private func operatorEntries(of id: FilterSentence.ID) -> [Entry] {
        MenuSearch(text).matches(options.operators(for: id), name: \.name).map {
            Entry(choice: .filterOperator($0.operator), name: $0.name, isSelected: $0.isSelected)
        }
    }

    /// Values of every property that fit the text, for a new filter. The detail says which property it is.
    private var foundValues: [Entry] {
        let known = properties.flatMap { info in
            (info.relativeOptions + info.options).map { (info: info, option: $0) }
        }
        let found = MenuSearch(text).matches(known, name: \.option.name, others: { [$0.option.key] }).map { found in
            var entry = Entry(found.option, of: found.info.property)
            entry.detail = [found.info.name, found.option.detail].compactMap(\.self).joined(separator: ", ")
            return entry
        }
        let phrases = properties.filter { $0.kind == .text }.map { info in
            var entry = phraseEntry(typedPhrase, of: info.property)
            entry.detail = info.name
            return entry
        }
        return found + phrases
    }

    private func valueEntries(of id: FilterSentence.ID) -> [Entry] {
        guard let info = info(of: id), let condition = options.condition(id),
              let filterOperator = condition.operator.known else { return [] }
        // Values the operator does not take are only remembered, not chosen.
        let chosen = condition.condition.values ?? []
        let search = MenuSearch(text)
        var entries: [Entry]
        switch info.kind {
        case .options:
            let ids = Set(chosen.flatMap { info.allOptions.options(for: $0) }.map(\.id))
            let others = info.otherOptions.filter { ids.contains($0.id) }
            entries = search.matches(info.relativeOptions + info.options + others, name: \.name, others: \.otherWords)
                .map { Entry($0, of: info.property, isSelected: ids.contains($0.id)) }
            // What is gone can only be taken out.
            let gone = options.sentence(id)?.values.filter(\.isMissing) ?? []
            entries += search.matches(gone, name: \.name).map {
                Entry(choice: .value($0.id, info.property), name: $0.name, icon: $0.icon, isSelected: true)
            }
        case .day:
            entries = dayEntries(info, chosen: chosen)
        case .text:
            entries = search.matches(chosen, name: \.self).map { phraseEntry($0, of: info.property, isSelected: true) }
            if !isTextEmpty, !chosen.contains(where: { $0.caseInsensitiveCompare(typedPhrase) == .orderedSame }) {
                entries.append(phraseEntry(typedPhrase, of: info.property))
            }
        }
        if let name = info.nameOfNone, info.canBeUnset, filterOperator.valueCount != .one {
            let none = Entry(
                choice: .noValue, name: name, icon: .property(info.property),
                isSelected: filterOperator.valueCount == .zero)
            entries += search.matches([none], name: \.name)
        }
        return entries
    }

    /// The relative days, the fixed days already chosen, and what the text means as a date. A date in words such
    /// as "завтра" offers the relative day and the fixed one; a date in numbers means the fixed one first.
    private func dayEntries(_ info: TaskPropertyInfo, chosen: [String]) -> [Entry] {
        let today = options.properties?.today
        func entry(_ day: Day) -> Entry {
            let value = day.description
            return Entry(
                choice: .value(value, info.property), name: today.map { day.name(today: $0) } ?? value,
                icon: .property(info.property), isSelected: chosen.contains(value))
        }
        let search = MenuSearch(text)
        let read = days.map(entry)
        let meant = info.options.filter { option in
            guard let today, let day = RelativeDay(rawValue: option.id)?.singleDay(today: today) else { return false }
            return days.contains(day)
        }
        let named = search.matches(info.options, name: \.name)
        let relative = (named + meant.filter { !named.contains($0) })
            .map { Entry($0, of: info.property, isSelected: chosen.contains($0.id)) }
        let fixed = search.matches(chosen.compactMap(Day.init).map(entry), name: \.name).filter { !read.contains($0) }
        let isInNumbers = text.contains(where: \.isNumber)
        return (isInNumbers ? read + relative : relative + read) + fixed
    }

    private var typedPhrase: String { text.trimmingCharacters(in: .whitespacesAndNewlines) }

    private func phraseEntry(_ phrase: String, of property: TaskProperty, isSelected: Bool = false) -> Entry {
        Entry(
            choice: .value(phrase, property), name: "“\(phrase)”", icon: .property(property),
            isSelected: isSelected)
    }

    // MARK: Inside

    private func info(of id: FilterSentence.ID) -> TaskPropertyInfo? {
        options.condition(id).flatMap(options.info(of:))
    }

    private func go(to step: Step?) {
        self.step = step
        text = ""
        days = []
        highlight.set(nil)
        if step == nil { isAdding = false }
    }

    private func finish(_ id: FilterSentence.ID) {
        if options.condition(id)?.isIncomplete ?? false { go(to: .values(id)) } else { close() }
    }
}

private extension FilterMenuModel.Entry {
    init(_ option: PropertyOption, of property: TaskProperty, isSelected: Bool = false) {
        self.init(
            choice: .value(option.id, property), name: option.name, detail: option.detail,
            icon: option.icon ?? .property(property), isSelected: isSelected)
    }
}

private extension PropertyOption {
    /// What else finds the option in a menu: the Project key, or the Project of a Status.
    var otherWords: [String] { [key, detail].compactMap(\.self) }
}

private extension RelativeDay {
    /// The day it stands for, nil for a range of days.
    func singleDay(today: Day) -> Day? {
        switch self {
        case .today, .yesterday, .tomorrow: days(today: today, firstWeekday: 2).lowerBound
        case .thisWeek, .lastWeek, .nextWeek, .thisMonth, .lastMonth, .nextMonth: nil
        }
    }
}
