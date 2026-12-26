import OrganaiserCore
import OrganaiserDesign
import SwiftUI

/// The panel over other apps (`.pop` of `prototype/organaiser-panel.prototype.html`): what is being said, then the Note
/// with the Tasks and Events found in it. What it does is decided in `DictationPanelModel`.
struct DictationPanelView: View {
    let panel: DictationPanelModel
    let hotkeys: HotkeysModel

    static let width: CGFloat = 620

    /// `.said`: how high the words get before they scroll, and the rows of a long list.
    private static let mostWords: CGFloat = 190
    private static let mostRows: CGFloat = 400

    @State private var isHovered = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var hotkey: String { hotkeys.keys(for: .capture)?.text ?? "" }

    var body: some View {
        VStack(spacing: 0) {
            switch panel.stage {
            case .listening: listening
            case .saving: saving
            case .result: if let page = panel.page { result(page) }
            case .offline: offline
            case .failed: failed
            case nil: EmptyView()
            }
        }
        .padding(1)  // The edge is a part of the box.
        .frame(width: Self.width, alignment: .top)
        .popSurface()
        .animation(reduceMotion ? nil : .easeOut(duration: 0.17), value: panel.stage)
        .hoversAnywhere { isHovered = $0 }
        .task(id: Closing(isDone: panel.isDone, isHovered: isHovered, canUndo: panel.canUndo)) { await closeWhenDone() }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Dictation")
        // Also when the app quits while the user speaks.
        .savesBeforeQuitting(panel)
    }

    // MARK: Closing by itself

    private struct Closing: Hashable {
        let isDone: Bool
        let isHovered: Bool
        let canUndo: Bool
    }

    /// Not under the pointer: the user may be reading, or about to click.
    private func closeWhenDone() async {
        guard panel.isDone, !isHovered else { return }
        try? await _Concurrency.Task.sleep(for: panel.canUndo ? .seconds(2.6) : .seconds(4.2))
        if !_Concurrency.Task.isCancelled, panel.isDone { panel.close() }
    }

    // MARK: Listening and saving

    private var listening: some View {
        VStack(spacing: 0) {
            words(prompt: panel.isOffline ? "Go on, all of it is recorded" : "Say a thought, or a few things at once")
                .foregroundStyle(ColorRole.text.color)
            PanelFooter {
                if panel.isListening {
                    ListeningWave()
                    Text(panel.isOffline ? "Listening. No network, the text follows" : "Listening")
                        .foregroundStyle(ColorRole.capture.color)
                        .padding(.leading, Spacing.xSmall)
                    Text(panel.start, style: .timer)
                        .monospacedDigit()
                        .padding(.leading, Spacing.xSmall)
                        .accessibilityHidden(true)
                }
                Spacer(minLength: 0)
                closeButton
                Button("Save note \(hotkey)", action: panel.finish).buttonStyle(AppButtonStyle())
            }
        }
    }

    private var saving: some View {
        VStack(spacing: 0) {
            words(prompt: "").foregroundStyle(ColorRole.textSecondary.color)
            PanelFooter {
                ProgressView().controlSize(.small).padding(.leading, Spacing.xSmall)
                Text("Cleaning up the text and looking for Tasks and Events…").padding(.leading, Spacing.xSmall)
                Spacer(minLength: 0)
                closeButton
            }
        }
    }

    /// The words as they come in, the last ones in view.
    private func words(prompt: String) -> some View {
        GrowingScroll(mostHeight: Self.mostWords) {
            SaidText(text: panel.words.isEmpty
                ? Text(prompt).foregroundStyle(ColorRole.textTertiary.color) : Text(panel.words))
        }
        .defaultScrollAnchor(.bottom, for: .sizeChanges)
    }

    private var closeButton: some View {
        Button(action: panel.close) {
            Text("Close")
            KeyCap("esc")
        }
        .buttonStyle(ChipButtonStyle(height: 28))
    }

    // MARK: The result

    private func result(_ page: NotePageModel) -> some View {
        VStack(spacing: 0) {
            DictatedNoteHeader(page: page, action: panel.openNote)
            if let problem = panel.problem { line(problem) }
            if let problem = page.dictation.problem { DictationProblem(problem: problem, panel: panel) }
            if !page.found.rows.isEmpty { rows(page) }
            PanelFooter {
                if panel.canUndo, page.found.countLeft == 0 {
                    Button(action: panel.undo) {
                        Text("Undo")
                        KeyCap("⌘Z")
                    }
                    .buttonStyle(ChipButtonStyle(height: 28))
                } else {
                    SavedMark()
                }
                Spacer(minLength: 0)
                closeButton
                if page.found.countLeft > 0 {
                    Button(page.found.countLeft > 1 ? "Add all ⌘↩" : "Add ↩", action: panel.addAll)
                        .buttonStyle(AppButtonStyle())
                }
            }
        }
        .task(id: page.noteID) { await page.follow() }
    }

    private func rows(_ page: NotePageModel) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(page.found.countLeft > 0 ? "\(page.found.countLeft) found in this note" : "All added")
                .lineHeight(adding: 4)
                .font(ControlFont.small)
                .foregroundStyle(ColorRole.textSecondary.color)
                .padding(.horizontal, Spacing.mediumPlus)
                .padding(.bottom, 5)
            if let problem = page.found.problem { line(problem.message) }
            ScrollViewReader { scroll in
                GrowingScroll(mostHeight: Self.mostRows) {
                    VStack(spacing: 0) {
                        NoteFindingRows(
                            found: page.found, projectKey: page.project?.key, highlightedID: page.found.highlightedID,
                            choose: { if $0.isAdded { panel.openNote() } else { panel.add($0.id) } },
                            dismiss: { panel.dismiss($0.id) })
                    }
                }
                .onChange(of: page.found.highlightedID) { _, row in scroll.scrollTo(row) }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, Spacing.medium)
        .padding(.top, 9)
        .padding(.bottom, Spacing.medium)
        .edgeLine(.top)
    }

    private func line(_ text: String) -> some View {
        Text(text)
            .font(ControlFont.small)
            .foregroundStyle(ColorRole.textSecondary.color)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 18)
            .padding(.bottom, Spacing.large)
    }

    private var offline: some View {
        VStack(spacing: 0) {
            PanelNote(
                title: "Dictation", text: "There is no network. The text of the note follows, and what is found in it "
                    + "comes to the corner of the screen.")
            PanelFooter {
                SavedMark()
                Spacer(minLength: 0)
                closeButton
            }
        }
    }

    // MARK: Nothing was saved

    private var failed: some View {
        VStack(spacing: 0) {
            SaidText(text: panel.isMicrophoneDenied
                ? Text("""
                        \(Text(panel.problem ?? "").foregroundStyle(ColorRole.capture.color))
                        Allow it once in System Settings, then press \(hotkey) again.
                        """)
                : Text(panel.problem ?? ""))
                .foregroundStyle(ColorRole.textTertiary.color)
            PanelFooter {
                Spacer(minLength: 0)
                closeButton
                Button(retryTitle, action: panel.confirm).buttonStyle(AppButtonStyle())
            }
        }
    }

    private var retryTitle: String {
        if panel.isMicrophoneDenied { return "Open System Settings… ↩" }
        return panel.needsKey ? "Open Settings ↩" : "Try again \(hotkey)"
    }
}

/// The Note of a dictation: a click opens it in Organaiser.
struct DictatedNoteHeader: View {
    let page: NotePageModel
    let action: () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            PanelNote(title: page.title, text: NoteSnippet.text(of: page.body), opens: isHovered)
                .background { if isHovered { ColorRole.trackerHover.color } }
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .help("Open the note")
        .accessibilityHint("Opens the note")
    }
}

/// `.saved`: the icon of a Note, its title and the start of its text.
private struct PanelNote: View {
    let title: String
    let text: String
    var opens = false

    var body: some View {
        HStack(alignment: .top, spacing: Spacing.large) {
            AppIcon(.note)
                .foregroundStyle(ColorRole.textSecondary.color)
                .padding(.top, 4)
            VStack(alignment: .leading, spacing: Spacing.tiny) {
                Text(title)
                    .lineHeight(adding: 4)
                    .font(PanelFont.note)
                    .foregroundStyle(ColorRole.text.color)
                    .lineLimit(2)
                if !text.isEmpty {
                    Text(text)
                        .lineHeight(adding: 4)
                        .font(PanelFont.summary)
                        .foregroundStyle(ColorRole.textSecondary.color)
                        .lineLimit(2)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            HStack(spacing: Spacing.xSmall) {
                Text("Open note")
                Image(systemName: "arrow.up.right")
            }
            .font(TextRole.callout.font)
            .foregroundStyle(ColorRole.textSecondary.color)
            .padding(.top, 3)
            .opacity(opens ? 1 : 0)
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(.horizontal, 18)
        .padding(.top, 15)
        .padding(.bottom, 13)
    }
}

/// What AI could not do with the dictation, with the way to fix it.
private struct DictationProblem: View {
    let problem: NoteFindingsModel.Problem
    let panel: DictationPanelModel

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: Spacing.medium) {
            Text(problem.message).foregroundStyle(ColorRole.textSecondary.color)
            Group {
                if problem.fix == .openSettings {
                    Button("Open Settings") {
                        panel.close()
                        panel.openVoiceSettings()
                    }
                }
                Button("Try Again", action: panel.tryAgain)
            }
            .buttonStyle(LinkButtonStyle())
            .fixedSize()
            Spacer(minLength: 0)
        }
        .font(ControlFont.small)
        .padding(.horizontal, 18)
        .padding(.bottom, Spacing.large)
    }
}

private struct SavedMark: View {
    var body: some View {
        HStack(spacing: 6) {
            AppIcon("checkmark")
            Text("Saved in Notes")
        }
        .padding(.leading, Spacing.xSmall)
    }
}

/// As high as its content, up to a limit where it scrolls.
private struct GrowingScroll<Content: View>: View {
    let mostHeight: CGFloat
    @ViewBuilder let content: Content

    var body: some View {
        ScrollView { content }
            .scrollBounceBehavior(.basedOnSize)
            .frame(maxHeight: mostHeight)
            .fixedSize(horizontal: false, vertical: true)
    }
}

/// `.said`: large, with 1.55 lines to a line of text.
private struct SaidText: View {
    let text: Text

    var body: some View {
        text
            .lineHeight(adding: 6)
            .font(PanelFont.field)
            .frame(maxWidth: .infinity, minHeight: 60, alignment: .topLeading)
            .padding(.horizontal, 18)
            .padding(.vertical, Spacing.xLarge)
    }
}
