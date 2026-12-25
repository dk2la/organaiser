#if DEBUG
import OrganaiserCore
import UIKit

extension Demo {
    /// Does with the button at the bottom what `--demo-entry=` says.
    @MainActor
    func use(_ button: EntryButtonModel, of actions: TaskActionsModel) async {
        guard let use = value("entry") else { return }
        try? await _Concurrency.Task.sleep(for: .seconds(1))
        if let text = value("text") {
            actions.perform(.quickEntry)
            actions.quickEntry.text = text
        }
        switch use {
        case "tap":
            button.press()
            button.release()
        case "hold": button.press()
        case "held":
            button.press()
            try? await _Concurrency.Task.sleep(for: .seconds(4.5))
            button.release()
        case "speak": button.dictate()
        case "outside": Launcher.capture.requestStart()
        default: break
        }
    }

    /// Opens what the launch arguments ask for.
    @MainActor
    func show(_ actions: TaskActionsModel) async {
        if let key = value("task") { await actions.tracker.openTask(withKey: key) }
        if value("newtask") != nil { actions.startNewTask() }
        await setAppearance()
        guard let keys = value("keys") else { return }
        try? await _Concurrency.Task.sleep(for: .seconds(1.5))
        for key in keys.split(separator: ",").map(String.init) {
            press(key)
            try? await _Concurrency.Task.sleep(for: .milliseconds(key == "wait" ? 1_000 : 300))
        }
    }

    @MainActor
    private var windows: [UIWindow] {
        UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.flatMap(\.windows)
    }

    /// Also of the window of the sheet for a new Task, which comes a moment later.
    @MainActor
    private func setAppearance() async {
        guard let appearance = value("appearance") else { return }
        for _ in 0..<5 {
            for window in windows { window.overrideUserInterfaceStyle = appearance == "dark" ? .dark : .light }
            try? await _Concurrency.Task.sleep(for: .milliseconds(200))
        }
    }

    /// `--demo-keys=<keys>`: `at:some words` puts the cursor behind these words in the text that has them, `text:hello`
    /// types, `file:/some/text.md` types what is in the file at once, `return` and `delete` are the keys of that name,
    /// `cmd+shift+k` those of a keyboard that is connected, and `wait` lets a moment pass.
    @MainActor
    private func press(_ name: String) {
        let views = windows.reversed().flatMap { texts(in: $0) }
        let parts = name.split(separator: ":", maxSplits: 1).map(String.init)
        if parts.count == 2, parts[0] == "at" { return putCursor(behind: parts[1], in: views) }
        guard name != "wait", let view = views.first(where: \.isFirstResponder) else { return }
        switch parts[0] {
        case "text": parts.last?.forEach { view.insertText(String($0)) }
        case "file": parts.last.flatMap { try? String(contentsOfFile: $0, encoding: .utf8) }.map(view.insertText)
        case "return": view.insertText("\n")
        case "delete": view.deleteBackward()
        default: press(shortcut: name, in: view)
        }
    }

    @MainActor
    private func putCursor(behind words: String, in views: [UITextView]) {
        guard let view = views.first(where: { $0.text.contains(words) }) else { return }
        view.becomeFirstResponder()
        view.selectedRange = NSRange(location: NSMaxRange((view.text as NSString).range(of: words)), length: 0)
    }

    @MainActor
    private func press(shortcut: String, in view: UITextView) {
        let parts = shortcut.split(separator: "+").map(String.init)
        var flags: UIKeyModifierFlags = []
        if parts.contains("cmd") { flags.insert(.command) }
        if parts.contains("shift") { flags.insert(.shift) }
        let command = view.keyCommands?.first { $0.input == parts.last && $0.modifierFlags == flags }
        command?.action.map { _ = view.perform($0, with: command) }
    }

    @MainActor
    private func texts(in view: UIView) -> [UITextView] {
        ((view as? UITextView).map { [$0] } ?? []) + view.subviews.flatMap { texts(in: $0) }
    }
}
#endif
