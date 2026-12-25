import OrganaiserCore
import OrganaiserDesign
import SwiftUI

/// Quick entry on the iPhone: the panel of the Mac above the keyboard. While the user speaks there is no keyboard, and
/// while they hold the button the panel stands above their finger. What it saves is decided in `QuickEntryModel`.
struct PhoneQuickEntry: View {
    @Bindable var entry: QuickEntryModel
    @State private var isShown = false
    @FocusState private var isWriting: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack(alignment: .bottom) {
            veil
            panel
                .padding(.horizontal, Spacing.medium)
                .padding(.bottom, bottomPadding)
                .offset(y: isShown || reduceMotion ? 0 : Spacing.large)
        }
        .overlay(alignment: .bottomTrailing) {
            if entry.isHeld { heldButton }
        }
        .opacity(isShown ? 1 : 0)
        .onAppear { withAnimation(.easeOut(duration: 0.18)) { isShown = true } }
        .accessibilityAction(.escape) { entry.close() }
        // Two fingers tap twice, as to end a call.
        .accessibilityAction(.magicTap) { if entry.isListening { entry.save() } else { entry.startDictation() } }
    }

    /// Over the keyboard, over the button under the finger, or over the tab bar.
    private var bottomPadding: CGFloat {
        if entry.isHeld { return EntryButton.clearance }
        return isTyping ? Spacing.medium : CaptureButtonStyle.tabBarHeight + Spacing.large
    }

    /// A tap beside the panel leaves it. A typed text stays for the next time, what was said is saved.
    private var veil: some View {
        ColorRole.overlay.color
            .ignoresSafeArea()
            .contentShape(Rectangle())
            .onTapGesture { entry.close() }
            .accessibilityElement()
            .accessibilityLabel("Close")
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { entry.close() }
            .accessibilitySortPriority(-1)
    }

    /// The button under the finger, which the veil covers.
    private var heldButton: some View {
        EntryButtonFace(isRecording: entry.isListening || entry.isStarting)
            .scaleEffect(reduceMotion ? 1 : 1.12)
            .inPlaceOfEntryButton()
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }

    private var panel: some View {
        VStack(alignment: .leading, spacing: 0) {
            if isTyping { field } else { words }
            if let summary = entry.eventSummary { eventLine(summary) }
            QuickEntryProblem(entry: entry)
            PanelFooter {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: Spacing.small) {
                        state
                        Spacer(minLength: 0)
                        buttons
                    }
                    // Large text sizes.
                    VStack(alignment: .leading, spacing: Spacing.xSmall) {
                        state
                        HStack(spacing: Spacing.small) { buttons }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    VStack(alignment: .leading, spacing: Spacing.xSmall) {
                        state
                        buttons
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
        .popSurface()
        .accessibilityElement(children: .contain)
        .accessibilityLabel(AppAction.quickEntry.title)
    }

    // MARK: The text

    private var isTyping: Bool { !entry.isHeld && !entry.isStarting && !entry.isListening }

    private var field: some View {
        TextField(entry.prompt, text: $entry.text, prompt: .panelPrompt(entry.prompt), axis: .vertical)
            .lineLimit(1...8)
            .focused($isWriting)
            .submitLabel(entry.purpose == .event ? .done : .return)
            .textFieldStyle(.plain)
            .modifier(EntryText())
            .onAppear { isWriting = true }
            .onChange(of: entry.text) { old, new in endOnReturn(from: old, to: new) }
            // Beside the few words too.
            .contentShape(Rectangle())
            .onTapGesture { isWriting = true }
    }

    /// An Event is one line: Return creates it. In a Note Return begins a new line, as everywhere on the iPhone.
    private func endOnReturn(from old: String, to new: String) {
        guard entry.purpose == .event, isWriting, new.count == old.count + 1, new.filter({ $0 != "\n" }) == old
        else { return }
        entry.text = old
        entry.save()
    }

    /// What the user says, with the last words in sight.
    private var words: some View {
        ScrollView {
            Group {
                if entry.text.isEmpty { Text.panelPrompt("Say a thought, or a few things at once") } else {
                    Text(entry.text)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .modifier(EntryText())
        }
        .defaultScrollAnchor(.bottom)
        .scrollBounceBehavior(.basedOnSize)
        .frame(maxHeight: 240)
        .fixedSize(horizontal: false, vertical: true)
    }

    private func eventLine(_ summary: String) -> some View {
        HStack(spacing: Spacing.medium) {
            AppIcon(.calendar)
            Text(summary)
        }
        .font(ControlFont.small)
        .foregroundStyle(ColorRole.textSecondary.color)
        .padding(.horizontal, 18)
        .padding(.bottom, Spacing.large)
    }

    // MARK: The line below

    @ViewBuilder private var state: some View {
        if entry.isListening {
            HStack(spacing: Spacing.medium) {
                ListeningWave()
                Text(entry.listeningText)
                    .foregroundStyle(ColorRole.capture.color)
            }
            .padding(.horizontal, Spacing.xSmall)
            .frame(minHeight: ChipButtonStyle.touchHeight)
            .accessibilityElement(children: .combine)
        } else if entry.isStarting {
            HStack(spacing: Spacing.small) {
                AppIcon(.microphone)
                Text("Starting…")
            }
            .padding(.horizontal, Spacing.medium)
            .frame(minHeight: ChipButtonStyle.touchHeight)
        } else if entry.canDictate, !entry.isHeld {
            Button { entry.startDictation() } label: {
                AppIcon(.microphone)
                Text("Speak")
            }
            .buttonStyle(ChipButtonStyle(height: ChipButtonStyle.touchHeight))
            .accessibilityHint("Records until you save it.")
        }
    }

    @ViewBuilder private var buttons: some View {
        if entry.isHeld {
            if !entry.isStarting {
                // Without a microphone the panel is there to write.
                Text(entry.isListening ? "Let go to save" : "Let go to write")
                    .frame(minHeight: ChipButtonStyle.touchHeight)
                    .padding(.horizontal, Spacing.xSmall)
            }
        } else {
            if entry.isListening {
                // The words stay in the panel, to go on by hand.
                Button("Stop") { entry.stopDictation() }
                    .buttonStyle(ChipButtonStyle(height: ChipButtonStyle.touchHeight))
            } else if entry.purpose == .note {
                Button("Find Tasks") { entry.save(finds: true) }
                    .buttonStyle(ChipButtonStyle(height: ChipButtonStyle.touchHeight))
                    .accessibilityLabel("Save and Find Tasks and Events")
            }
            Button(entry.purpose == .event ? "Create Event" : "Save note") { entry.save() }
                .buttonStyle(AppButtonStyle(height: ChipButtonStyle.touchHeight))
        }
    }
}

/// `.pop textarea`
private struct EntryText: ViewModifier {
    func body(content: Content) -> some View {
        content
            .font(TextRole.body.font)
            .foregroundStyle(ColorRole.text.color)
            .padding(.horizontal, 18)
            .padding(.vertical, Spacing.xLarge)
            .frame(minHeight: 92, alignment: .top)
    }
}
