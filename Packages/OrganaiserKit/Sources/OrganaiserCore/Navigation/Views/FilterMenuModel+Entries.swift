import Foundation

/// What the filter menu shows.
extension FilterMenuModel {
    /// The grey text of the empty field.
    public var prompt: String {
        switch step {
        case .add, nil: "Filter…"
        case .property: "Filter by…"
        case .filterOperator: "Compare…"
        case .match: "Match…"
        case .values(let id):
            switch info(of: id)?.kind {
            case .day: "Day, e.g. fri or 24 Dec…"
            case .text: "Words to look for…"
            case .options, nil: "\(info(of: id)?.name ?? "Value")…"
            }
        }
    }

    /// The heading of the menu where it is a sheet.
    public var title: String {
        switch step {
        case .add, nil: "Add Filter"
        case .property: "Filter By"
        case .filterOperator: "Compare"
        case .match: "Match"
        case .values(let id): info(of: id)?.name ?? "Values"
        }
    }

    /// The grey text of the empty field in a sheet, whose title names the property already.
    public var sheetPrompt: String {
        if case .values(let id) = step, info(of: id)?.kind != .options { prompt } else { "Search" }
    }

    /// Whether typing is worth a field where the keyboard takes half of the screen: not for a few fixed choices.
    public var offersSearch: Bool {
        switch step {
        case .filterOperator, .match, nil: false
        case .add, .property: true
        case .values(let id):
            info(of: id).map { $0.kind != .options || $0.relativeOptions.count + $0.options.count > 7 } ?? false
        }
    }

    /// Whether the menu asks for days, so that a calendar helps.
    public var asksForDay: Bool {
        if case .values(let id) = step { info(of: id)?.kind == .day } else { false }
    }

    /// The first day the condition compares with that is not relative.
    public var chosenDay: Day? {
        guard asksForDay, case .values(let id) = step else { return nil }
        return options.condition(id)?.condition.values?.lazy.compactMap { Day($0) }.first
    }

    /// What the menu says while it has no entries.
    public var emptyText: String {
        guard isTextEmpty else { return "No matches" }
        if case .values(let id) = step, info(of: id)?.kind == .text { return "Type words and press Return" }
        return "Nothing to choose from"
    }

    /// The entries that fit the text, best first.
    public var entries: [Entry] {
        switch step {
        case nil: []
        case .add: propertyEntries(selected: nil) + (isTextEmpty ? [] : foundValues) + clearEntry
        case .property(let id):
            (options.sentence(id)?.property.map { propertyEntries(selected: $0) } ?? [])
                + action(.remove, "Remove filter")
        case .match: matchEntries
        case .filterOperator(let id): operatorEntries(of: id)
        case .values(let id): valueEntries(of: id)
        }
    }

    var isTextEmpty: Bool { MenuSearch(text).isEmpty }

    private var properties: [TaskPropertyInfo] { options.properties?.properties.filter(\.isWorthFiltering) ?? [] }

    private var clearEntry: [Entry] { options.hasFilter ? action(.clear, "Remove all filters") : [] }

    private func action(_ choice: FilterMenuChoice, _ name: String) -> [Entry] {
        MenuSearch(text).matches([Entry(choice: choice, name: name)], name: \.name)
    }

    private var matchEntries: [Entry] {
        MenuSearch(text).matches(TaskFilter.Match.allCases.map {
            Entry(choice: .match($0), name: $0.name, isSelected: $0 == options.match)
        }, name: \.name)
    }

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
        let list = options.properties
        let today = list?.today
        func entry(_ day: Day) -> Entry {
            let value = day.description
            return Entry(
                choice: .value(value, info.property),
                name: list.map { day.name(today: $0.today, in: $0.locale) } ?? value,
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
