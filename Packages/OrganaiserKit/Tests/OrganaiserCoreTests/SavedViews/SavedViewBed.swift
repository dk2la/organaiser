import OrganaiserCore

/// Changing Saved views and reading them, as the user sees them.
extension CommandLayer {
    @discardableResult
    func view(
        _ name: String, _ settings: ViewSettings = ViewSettings(), icon: SavedViewIcon? = nil, isPinned: Bool? = nil
    ) async throws -> SavedView {
        try await execute(
            CreateSavedView(name: name, icon: icon, isPinned: isPinned, settings: settings), as: .user)
    }

    @discardableResult
    func edit(
        _ view: String, name: String? = nil, icon: SavedViewIcon? = nil, isPinned: Bool? = nil,
        settings: ViewSettings? = nil
    ) async throws -> SavedView {
        try await execute(
            EditSavedView(view: view, name: name, icon: icon, isPinned: isPinned, settings: settings), as: .user)
    }

    func move(_ view: String, after: String? = nil, before: String? = nil) async throws {
        _ = try await execute(MoveSavedView(view: view, after: after, before: before), as: .user)
    }

    func views() async throws -> [SavedView] {
        try await execute(ListSavedViews(), as: .user)
    }

    /// The names in order, the pinned ones with a star.
    func outline() async throws -> [String] {
        try await views().map { $0.name + ($0.isPinned ? "*" : "") }
    }
}

/// The error `body` ends with; nil when it does not fail.
func commandError<Output>(_ body: () async throws -> Output) async -> CommandError? {
    do {
        _ = try await body()
        return nil
    } catch {
        return error as? CommandError
    }
}
