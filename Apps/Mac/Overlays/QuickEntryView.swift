import OrganaiserCore
import OrganaiserDesign
import SwiftUI

/// Quick entry (`quick()` of the redesign prototype): a text and what to do with it. What it saves is decided in
/// `QuickEntryModel`.
struct QuickEntryView: View {
    @Bindable var entry: QuickEntryModel
    @Environment(\.openURL) private var openURL

    var body: some View {
        VStack(spacing: 0) {
            EntryTextEditor(
                text: $entry.text, prompt: prompt, isEditable: !entry.isListening,
                actions: EntryTextEditor.Actions(
                    save: { entry.save() }, find: { entry.save(finds: true) }, leave: { entry.close() }))
            if let problem = entry.problem { problemLine(problem) }
            PanelFooter {
                if entry.isListening { listening } else if entry.canDictate { speakButton }
                Spacer(minLength: 0)
                switch entry.purpose {
                case .note:
                    Button { entry.save(finds: true) } label: {
                        Text("Find Tasks and Events")
                        KeyCap("⌘↩")
                    }
                    .buttonStyle(ChipButtonStyle())
                    Button("Save note ↩") { entry.save() }
                        .buttonStyle(AppButtonStyle())
                case .event:
                    if let summary = entry.eventSummary { Text(summary).lineLimit(1) }
                    Button("Create Event ↩") { entry.save() }
                        .buttonStyle(AppButtonStyle())
                }
            }
        }
        .accessibilityLabel(AppAction.quickEntry.title)
        // Also when the window closes, or the app quits, while the user speaks.
        .savesTypedTexts(of: entry)
    }

    private var prompt: String {
        entry.purpose == .event ? "Call with Anna tomorrow 15:00" : "Write a thought, or a few things at once"
    }

    private var speakButton: some View {
        Button { entry.startDictation() } label: {
            AppIcon(.microphone)
            Text("Speak")
        }
        .buttonStyle(ChipButtonStyle())
        .help(AppAction.dictate.readableKeys.first ?? "")
    }

    /// A click ends it, as `⇧Q` does.
    private var listening: some View {
        Button { entry.stopDictation() } label: {
            HStack(spacing: Spacing.medium) {
                ListeningWave()
                Text(entry.isOffline ? "Listening. No network, the text follows" : "Listening")
                    .foregroundStyle(ColorRole.capture.color)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help("Stop (\(AppAction.dictate.readableKeys.first ?? ""))")
    }

    /// Where the user turns microphone access back on.
    private static let microphoneSettingsURL = URL(
        string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Microphone")

    private func problemLine(_ problem: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: Spacing.medium) {
            Text(problem).foregroundStyle(ColorRole.capture.color)
            Spacer(minLength: 0)
            if entry.isMicrophoneDenied, let url = Self.microphoneSettingsURL {
                Button("Open System Settings…") { openURL(url) }
                    .buttonStyle(ChipButtonStyle())
            }
        }
        .font(ControlFont.small)
        .padding(.horizontal, 18)
        .padding(.bottom, Spacing.large)
    }
}
