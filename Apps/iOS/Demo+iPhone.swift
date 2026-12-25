#if DEBUG
import OrganaiserCore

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
}
#endif
