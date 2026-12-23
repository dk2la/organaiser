import Foundation
import Observation

/// The dialog for the name and the icon of a Saved view, without any UI.
@MainActor
@Observable
public final class SavedViewEditorModel: Identifiable {
    public var name: String
    public var icon: SavedViewIcon
    /// Why the last try to save failed, e.g. because another Saved view has the name.
    public private(set) var errorMessage: String?

    /// The Saved view as it was when the dialog opened.
    private let view: SavedView
    private let tracker: TrackerModel

    init(_ view: SavedView, tracker: TrackerModel) {
        self.view = view
        self.tracker = tracker
        name = view.name
        icon = view.icon
    }

    public var canSave: Bool { !trimmedName.isEmpty }

    private var trimmedName: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }

    /// Saves what the user changed; the rest stays as it is, also when it changed on another device meanwhile.
    /// - Returns: whether the dialog can close.
    public func save() async -> Bool {
        guard canSave else { return false }
        let (name, icon) = (trimmedName == view.name ? nil : trimmedName, icon == view.icon ? nil : icon)
        guard name != nil || icon != nil else { return true }
        do {
            _ = try await tracker.commands.execute(
                EditSavedView(view: view.id.uuidString, name: name, icon: icon), as: .user)
        } catch {
            errorMessage = error.localizedDescription
            return false
        }
        await tracker.refresh()
        return true
    }
}
