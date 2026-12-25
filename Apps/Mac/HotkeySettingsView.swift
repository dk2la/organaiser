import KeyboardShortcuts
import OrganaiserCore
import OrganaiserDesign
import SwiftUI

/// Settings of the hotkeys that work in every app.
struct HotkeySettingsView: View {
    let hotkeys: HotkeysModel

    var body: some View {
        Form {
            ForEach(GlobalHotkey.allCases) { hotkey in
                Section {
                    KeyboardShortcuts.Recorder(hotkey.title, shortcut: keys(of: hotkey))
                        .shortcutValidation { shortcut in
                            hotkeys.whyNot(HotkeyKeys(shortcut), for: hotkey).map { .disallow(reason: $0) } ?? .allow
                        }
                    if let problem = hotkeys.problem(with: hotkey) {
                        Label(problem.message, systemImage: "exclamationmark.triangle")
                            .foregroundStyle(ColorRole.pillDueSoonText.color)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                } footer: {
                    Text(hotkey.explanation)
                }
            }
        }
        .formStyle(.grouped)
        // Another app may have started since.
        .onAppear { hotkeys.checkAgain() }
    }

    private func keys(of hotkey: GlobalHotkey) -> Binding<KeyboardShortcuts.Shortcut?> {
        Binding { hotkeys.keys(for: hotkey)?.shortcut } set: { hotkeys.set($0.map(HotkeyKeys.init), for: hotkey) }
    }
}

private extension GlobalHotkey {
    var explanation: String {
        switch self {
        case .capture: "Opens the Capture window from any app and starts recording; press it again to stop."
        case .newTask: "Opens the dialog for a new Task over any app. Closing it takes you back to where you were."
        }
    }
}
