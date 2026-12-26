import Observation

/// The short message at the bottom of the window: what an action did, with a way to take it back, or why it did
/// nothing. A newer one replaces it, and it goes away by itself.
///
/// Every screen shows its messages here: `actions.toasts.show("Note moved to Trash") { await undo() }`. While it
/// offers undo, `⌘Z` outside a text runs that, on every screen.
@MainActor
@Observable
public final class ToastModel {
    public struct Toast: Identifiable, Hashable, Sendable {
        public let id: Int
        public let text: String
        public let canUndo: Bool
    }

    public private(set) var toast: Toast?
    @ObservationIgnored private var undoing: (@MainActor () async -> Void)?
    @ObservationIgnored private var count = 0

    public init() {}

    /// - Parameter undo: takes back what the message tells about; without it there is no Undo.
    public func show(_ text: String, undo: (@MainActor () async -> Void)? = nil) {
        count += 1
        toast = Toast(id: count, text: text, canUndo: undo != nil)
        undoing = undo
    }

    public func close() {
        toast = nil
        undoing = nil
    }

    /// Closes this message, unless another one took its place meanwhile.
    public func close(_ toast: Toast) {
        if self.toast?.id == toast.id { close() }
    }

    /// What Undo runs, once: the message is gone then.
    func takeUndo() -> (@MainActor () async -> Void)? {
        guard let undoing else { return nil }
        close()
        return undoing
    }
}
