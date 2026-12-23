extension SavedView {
    /// What turned this Saved view into `other`, for the Activity log.
    func changeSummary(to other: SavedView) -> String {
        let name = "Saved view “\(other.name)”"
        var renamed = self, moved = self
        renamed.name = other.name
        if renamed == other { return "Renamed Saved view “\(self.name)” to “\(other.name)”" }
        moved.isPinned = other.isPinned
        moved.position = other.position
        guard moved == other else { return "Changed \(name)" }
        if isPinned == other.isPinned { return "Reordered \(name)" }
        return "\(other.isPinned ? "Pinned" : "Unpinned") \(name)"
    }
}
