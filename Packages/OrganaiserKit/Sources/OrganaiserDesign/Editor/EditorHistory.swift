#if canImport(UIKit)
import Foundation

/// What can be undone in the text of the iPhone. UIKit remembers only what the keyboard does by itself; here every
/// change of the text is seen, whoever makes it, so undoing all of them always brings the text back. A word that is
/// typed is one step.
@MainActor
final class EditorHistory {
    struct Change: Hashable {
        var start: Int
        var old: [UInt16]
        var new: [UInt16]

        var end: Int { start + new.count }
        var undone: Change { Change(start: start, old: new, new: old) }
    }

    private final class Step {
        var changes: [Change]
        let before: Range<Int>
        var after: Range<Int>

        init(_ change: Change, before: Range<Int>) {
            (changes, self.before, after) = ([change], before, change.end..<change.end)
        }
    }

    let manager: UndoManager = {
        let manager = UndoManager()
        manager.groupsByEvent = false  // Every step is a group.
        return manager
    }()
    /// Makes changes in the text and selects something.
    var apply: ([Change], Range<Int>) -> Void = { _, _ in }

    /// While an input method puts a word together, which is one step however often it changes.
    var isComposing = false { didSet { if oldValue, !isComposing { open = nil } } }

    /// The step that the next change may still belong to.
    private var open: Step?
    private var isOneStep = false

    func forget() {
        manager.removeAllActions()
        open = nil
    }

    func record(_ change: Change, selection: Range<Int>) {
        guard !manager.isUndoing, !manager.isRedoing, change.old != change.new else { return }
        if let open, add(change, to: open) { return }
        let step = Step(change, before: selection)
        open = step
        manager.beginUndoGrouping()
        register(step, isUndone: false)
        if !isOneStep { manager.setActionName("Typing") }
        manager.endUndoGrouping()
    }

    /// Everything that `change` does belongs together, and nothing that comes later belongs to it.
    func asOneStep(selecting selection: Range<Int>, _ change: () -> Void) {
        open = nil
        isOneStep = true
        change()
        isOneStep = false
        open?.after = selection
        open = nil
    }

    /// The user put the cursor somewhere else: what is typed there is another step.
    func cursorMoved(to selection: Range<Int>) {
        if !isComposing, open?.after != selection { open = nil }
    }

    private func add(_ change: Change, to step: Step) -> Bool {
        guard let last = step.changes.last else { return false }
        if isOneStep || isComposing {
            step.changes.append(change)
        } else if change.old.isEmpty, last.old.isEmpty, change.start == last.end, !startsWord(change, after: last) {
            step.changes[step.changes.count - 1].new += change.new
        } else if change.new.isEmpty, last.new.isEmpty, change.start + change.old.count == last.start {
            step.changes[step.changes.count - 1] = Change(start: change.start, old: change.old + last.old, new: [])
        } else {
            return false
        }
        step.after = change.end..<change.end
        return true
    }

    private func startsWord(_ change: Change, after last: Change) -> Bool {
        func isSpace(_ unit: UInt16?) -> Bool { unit == 0x20 || unit == 0x09 || unit == 0x0A }
        return isSpace(last.new.last) && !isSpace(change.new.first)
    }

    private func register(_ step: Step, isUndone: Bool) {
        manager.registerUndo(withTarget: self) { history in
            MainActor.assumeIsolated {
                history.open = nil
                history.register(step, isUndone: !isUndone)
                if isUndone {
                    history.apply(step.changes, step.after)
                } else {
                    history.apply(step.changes.reversed().map(\.undone), step.before)
                }
            }
        }
    }
}
#endif
