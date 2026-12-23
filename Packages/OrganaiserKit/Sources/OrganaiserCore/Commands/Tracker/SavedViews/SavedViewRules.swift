import Foundation

/// Descriptions the commands on Saved views share.
enum SavedViewArguments {
    static let view = "The Saved view: its name (any case) or its id, as list_saved_views returns it."
    static let icon = "The icon next to the name."
    static let isPinned = "Whether the sidebar shows it."
    static let settings = """
        What the view shows and how: query takes the arguments of list_tasks. Names and keys of Projects, Statuses and \
        labels in the filter are stored as ids, so renaming them later changes nothing. So are the keys of parents.
        """
}

extension TrackerState {
    /// The Saved view a command means, by name or id, or an error on `field`.
    func savedView(_ reference: String, field: String = "view") throws(CommandError) -> SavedView {
        let reference = reference.trimmingCharacters(in: .whitespacesAndNewlines)
        let named = orderedSavedViews.first { $0.name.lowercased() == reference.lowercased() }
        if let view = named ?? UUID(uuidString: reference).flatMap({ savedViews[$0] }) { return view }
        let names = orderedSavedViews.map { "“\($0.name)”" }.joined(separator: ", ")
        throw .validation(
            field: field,
            message: "There is no Saved view “\(reference)”." + (names.isEmpty ? "" : " The Saved views are \(names)."))
    }

    /// `name` trimmed, or a validation error when it is empty or another Saved view has it.
    /// `excluding` is the one being renamed.
    func validSavedViewName(_ name: String, excluding: SavedView.ID? = nil) throws(CommandError) -> String {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { throw .validation(field: "name", message: "A Saved view needs a name.") }
        let taken = savedViews.values.first { $0.id != excluding && $0.name.lowercased() == name.lowercased() }
        if let taken {
            throw .validation(field: "name", message: "There is already a Saved view named “\(taken.name)”.")
        }
        return name
    }
}

extension CommandContext {
    /// `settings` as they are stored, or an error when they cannot be shown. Settings that replace some this version
    /// cannot show either, because a later one made them, are stored as they are.
    func storable(
        _ settings: ViewSettings, replacing old: ViewSettings? = nil
    ) throws(CommandError) -> ViewSettings {
        do {
            try check(settings)
        } catch {
            guard let old, (try? check(old)) == nil else { throw error }
            return settings
        }
        var result = settings
        result.query.filter = settings.query.filter?.withIDs(in: ViewContext(self))
        return result
    }

    private func check(_ settings: ViewSettings) throws(CommandError) {
        _ = try settings.layout?.required(in: "layout") { "A view has no layout “\($0)”." }
        for name in settings.visiblePropertyNames {
            _ = try name.required(in: "shownProperties") { "A view cannot show the property “\($0)”." }
        }
        var context = self
        _ = try ListTasks(settings.query).execute(in: &context)
    }
}

private extension TaskFilter {
    /// The filter with ids in place of names and keys of records.
    func withIDs(in context: ViewContext) -> TaskFilter {
        var result = self
        result.conditions = conditions?.map { $0.withIDs(in: context) }
        result.groups = groups?.map { $0.withIDs(in: context) }
        return result
    }
}

private extension TaskCondition {
    func withIDs(in context: ViewContext) -> TaskCondition {
        guard let definition = property.known?.definition, case .options(_, _, let all) = definition.values,
              let values else { return self }
        let options = all(context)
        var result = self
        result.values = values.flatMap { value -> [String] in
            var ids = options.options(for: value).map(\.id)
            // Not every value is offered, e.g. a Task that has no subtasks yet as a parent.
            if ids.isEmpty, let id = definition.lookUp?.find(value.trimmed, context) { ids = [id] }
            guard !ids.isEmpty, ids.allSatisfy({ UUID(uuidString: $0) != nil }) else { return [value] }
            // The name of several labels asks for one of them; with their ids a Task would need all.
            return ids.count > 1 && `operator`.known == .includesAll ? [value] : ids
        }
        return result
    }
}
