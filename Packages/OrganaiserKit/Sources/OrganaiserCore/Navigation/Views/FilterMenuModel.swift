import Foundation
import Observation

/// What an entry of the filter menu stands for.
enum FilterMenuChoice: Hashable {
    case property(TaskProperty)
    case filterOperator(FilterOperator)
    case value(String, TaskProperty)
    /// Tasks without a value, e.g. "No priority".
    case noValue
    case match(TaskFilter.Match)
    /// Takes the condition out of the filter.
    case remove
    /// Takes everything out of it.
    case clear
}

/// The menu that adds a filter or edits one part of it. It filters while typing and works with the keyboard
/// alone: arrows move the highlight, Return chooses, Backspace in the empty field goes back, Esc closes, and
/// left and right in the empty field go through the parts of the filter.
@MainActor
@Observable
public final class FilterMenuModel: Identifiable {
    /// What the menu asks for.
    public enum Step: Hashable, Sendable {
        /// The property of a new filter. Typing also finds values, so "high" gives "Priority is High" at once.
        case add
        case property(FilterSentence.ID)
        case filterOperator(FilterSentence.ID)
        case values(FilterSentence.ID)
        /// Whether all conditions have to fit or any one.
        case match
    }

    /// Where the menu stands. It stays there while the menu goes on to another step.
    public enum Place: Hashable, Sendable {
        /// At the button that filters, while there is no filter bar.
        case button
        /// At a part of the filter bar; `.add` is its `+`.
        case bar(Step)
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
            case .match(let match): "match:\(match.rawValue)"
            case .remove: "remove"
            case .clear: "clear"
            }
        }
    }

    let options: ViewOptionsModel
    /// nil while the menu is closed.
    public private(set) var step: Step?
    public private(set) var place: Place?
    /// What the user typed. Change it with `type(_:)`.
    public private(set) var text = ""
    /// The days `text` can mean.
    var days: [Day] = []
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
        place = step == .add && !options.hasFilter ? .button : .bar(step)
        go(to: step)
    }

    /// The condition that is being added and has no value yet: the filter bar leaves it out until then.
    public var newCondition: FilterSentence.ID? {
        guard isAdding, case .values(let id) = step, options.condition(id)?.isIncomplete ?? false else { return nil }
        return id
    }

    /// Goes to the next or the previous part of the filter bar, whose last part adds a filter. Stops at the ends.
    public func movePart(by offset: Int) {
        guard let step, isTextEmpty else { return }
        options.finishEditing()
        let parts = parts
        guard let current = parts.firstIndex(of: isAdding ? .add : step) else { return close() }
        let next = min(max(current + offset, 0), parts.count - 1)
        // A condition that was being added and got no value is gone, so the menu asks again.
        if next != current || isAdding && step != .add { open(parts[next]) }
    }

    /// The parts of the filter bar that can be edited, in order.
    private var parts: [Step] {
        let conditions = options.conditions.flatMap { sentence -> [Step] in
            guard sentence.property != nil else { return [.property(sentence.id)] }  // It can only be removed.
            return [.property(sentence.id), .filterOperator(sentence.id)]
                + (sentence.values.isEmpty ? [] : [.values(sentence.id)])
        }
        return conditions + (options.hasSeveralConditions ? [.match] : []) + [.add]
    }

    /// Closes the menu. A condition that got no value goes away.
    public func close() {
        go(to: nil)
        options.finishEditing()
    }

    /// Whether the menu came to the values of a new filter from its property.
    public var canGoBack: Bool { if isAdding, case .values = step { true } else { false } }

    /// Goes back from the values of a new filter to its property. Returns whether there was a way back.
    @discardableResult
    public func back() -> Bool {
        guard canGoBack else { return false }
        options.finishEditing()
        go(to: .add)
        return true
    }

    // MARK: Typing and moving

    /// Filters the menu. In a menu of days it also reads the text as a date, which is why it waits.
    public func type(_ text: String) async {
        edit(text)
        await readDays()
    }

    /// Filters the menu without reading the text as a date; call `readDays()` after it.
    public func edit(_ text: String) {
        guard text != self.text else { return }
        self.text = text
        highlight.set(nil)
        days = []
    }

    /// Reads the text as a date in a menu of days.
    public func readDays() async {
        let text = text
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
            change(entry.choice, at: step)
        }
    }

    /// The entries that change the filter as a whole.
    private func change(_ choice: FilterMenuChoice, at step: Step) {
        switch (step, choice) {
        case (.match, .match(let match)): options.setMatch(match)
        case (.property(let id), .remove): options.removeCondition(id)
        case (_, .clear): options.clearFilter()
        default: return
        }
        close()
    }

    /// Chooses a day in the calendar.
    public func choose(_ day: Day) {
        guard asksForDay, case .values(let id) = step else { return }
        toggle(day.description, for: id)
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

    // MARK: Inside

    func info(of id: FilterSentence.ID) -> TaskPropertyInfo? {
        options.condition(id).flatMap(options.info(of:))
    }

    private func go(to step: Step?) {
        self.step = step
        text = ""
        days = []
        highlight.set(nil)
        switch step {
        case .property, .filterOperator, .match: highlight.set(entries.first(where: \.isSelected)?.id)
        case .add, .values: break
        case nil:
            isAdding = false
            place = nil
        }
    }

    private func finish(_ id: FilterSentence.ID) {
        if options.condition(id)?.isIncomplete ?? false { go(to: .values(id)) } else { close() }
    }
}
