import OrganaiserCore
import OrganaiserDesign
import SwiftUI

/// Quick entry (`quick()` of the redesign prototype): a text and what to do with it. What it saves is decided in
/// `QuickEntryModel`.
struct QuickEntryView: View {
    @Bindable var entry: QuickEntryModel

    var body: some View {
        VStack(spacing: 0) {
            EntryTextEditor(
                text: $entry.text, prompt: entry.prompt, isEditable: !entry.isListening,
                actions: EntryTextEditor.Actions(
                    save: { entry.save() }, find: { entry.save(finds: true) }, leave: { entry.close() }))
            QuickEntryProblem(entry: entry)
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
                Text(entry.listeningText)
                    .foregroundStyle(ColorRole.capture.color)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help("Stop (\(AppAction.dictate.readableKeys.first ?? ""))")
    }
}
