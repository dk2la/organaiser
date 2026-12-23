import Foundation


extension TrackerState {
    /// The pinned Saved views, then the others, each in the user's order.
    var orderedSavedViews: [SavedView] { savedViews.values.sorted(by: <) }

    /// The place after every other Saved view that is pinned, or not pinned.
    func lastPosition(for id: SavedView.ID, isPinned: Bool, now: Date) -> String {
        let last = orderedSavedViews.last { $0.isPinned == isPinned && $0.id != id }
        return OrderText.after(last?.position ?? "", now: now, for: id)
    }

    /// Two Saved views with the same name (each device made one offline) both stay, because they can show different
    /// Tasks: the later one (createdAt, then id) gets a number. The rule is deterministic, so all devices agree.
    /// Returns the changed records.
    mutating func renameSavedViewsWithTheSameName() -> [TrackerRecord] {
        var changed: [TrackerRecord] = []
        for (_, group) in savedViewsWithTheSameName.sorted(by: { $0.key < $1.key }) {
            let later = group.sorted { ($0.createdAt, $0.id.uuidString) < ($1.createdAt, $1.id.uuidString) }.dropFirst()
            for var view in later {
                view.name = Status.freeName(like: view.name, besides: savedViews.values.map(\.name))
                savedViews[view.id] = view
                changed.append(.savedView(view))
            }
        }
        return changed
    }

    /// Words for `ruleViolation`.
    var repeatedSavedViewProblem: String? {
        savedViewsWithTheSameName.min { $0.key < $1.key }.map { _, views in
            "two Saved views would be named “\(views.map(\.name).min() ?? "")”."
        }
    }

    private var savedViewsWithTheSameName: [String: [SavedView]] {
        Dictionary(grouping: savedViews.values) { $0.name.lowercased() }.filter { $0.value.count > 1 }
    }
}
