import OrganaiserCore

/// What the filter bar shows: every condition as a sentence in parts. Plain data.
struct FilterBarContent: Hashable {
    /// One condition, e.g. "Priority" "is any of" "Urgent, High".
    struct Chip: Hashable, Identifiable {
        let id: FilterSentence.ID
        /// nil for a property that only a later version knows; such a condition can only be removed.
        let icon: TaskPropertyIcon?
        let property: String
        let `operator`: String
        let values: [Value]
        /// The whole sentence, for VoiceOver.
        let spoken: String

        var canBeEdited: Bool { icon != nil }
    }

    struct Value: Hashable {
        /// nil where it would only repeat the icon of the property.
        let icon: TaskPropertyIcon?
        var text: String
    }

    /// How many values show by name; the others are counted.
    static let mostValues = 2

    let chips: [Chip]
    let groups: [FilterGroupSentence]
    /// "all" or "any"; nil while there is nothing to match in different ways.
    let match: String?

    var isEmpty: Bool { chips.isEmpty && groups.isEmpty }

    /// - Parameter hidden: the condition that is being added and has no value yet.
    @MainActor
    init(_ options: ViewOptionsModel, hidden: FilterSentence.ID? = nil) {
        chips = options.conditions.filter { $0.id != hidden }.map(Chip.init)
        groups = options.conditionGroups
        match = chips.count + groups.count > 1 ? options.match?.name ?? "Match" : nil
    }
}

private extension FilterBarContent.Chip {
    init(_ sentence: FilterSentence) {
        id = sentence.id
        icon = sentence.property.map { TaskPropertyIcon(.property($0)) }
        property = sentence.propertyName
        `operator` = sentence.operatorName
        spoken = sentence.text
        let icon = icon
        var values = sentence.values.prefix(FilterBarContent.mostValues).map { value in
            let own = value.icon.map { TaskPropertyIcon($0) }
            return FilterBarContent.Value(
                icon: own == icon ? nil : own,
                text: TaskValue.short(value.name) + (value.detail.map { " (\(TaskValue.short($0)))" } ?? ""))
        }
        // "Urgent, High +1"
        for index in values.indices.dropLast() { values[index].text += "," }
        let rest = sentence.values.count - values.count
        if rest > 0 { values.append(FilterBarContent.Value(icon: nil, text: "+\(rest)")) }
        self.values = values
    }
}
