import OrganaiserCore
import OrganaiserDesign
import SwiftUI

/// The Comments on the open Task and the changes to it as one story, and a field for the next Comment. Comments stand
/// out as cards; a change is one quiet line, and many in a row fold up. For the Mac and the iPhone.
struct TaskPageTimeline: View {
    @Bindable var model: TaskPageModel

    var body: some View {
        let entries = model.timelineEntries
        VStack(alignment: .leading, spacing: Spacing.medium) {
            if !entries.isEmpty {
                TaskPageSectionTitle("Timeline")
                if model.earlierItemCount > 0 {
                    TimelineButton(title: "Show \(model.earlierItemCount) earlier", icon: "chevron.up") {
                        _Concurrency.Task { await model.showEarlierItems() }
                    }
                }
                ForEach(entries) { entry in
                    switch entry {
                    case .comment(let comment): TimelineComment(comment: comment, model: model)
                    case .change(let change, let count):
                        TimelineChange(change: change, count: count, locale: model.locale)
                    case .folded(let id, let count):
                        TimelineButton(title: "Show \(count) changes", icon: "ellipsis") { model.unfold(id) }
                    }
                }
            }
            NewComment(model: model)
        }
    }
}

/// When something happened, as short as possible.
private func moment(_ time: Date, in locale: Locale) -> String {
    RelativeDays(now: .now, timeZone: .current, locale: locale).moment(time)
}

/// The same in full, for the tooltip.
private func fullMoment(_ time: Date, in locale: Locale) -> String {
    time.formatted(Date.FormatStyle(date: .complete, time: .shortened, locale: locale))
}

/// One change: what happened, who did it and when.
private struct TimelineChange: View {
    let change: TimelineItem
    let count: Int
    /// How the user writes dates.
    let locale: Locale

    var body: some View {
        let actor = ActorMarker.pill(for: change.actor)
        HStack(alignment: .firstTextBaseline, spacing: TrackerMetrics.current.iconSpacing) {
            TaskPropertyIconView(.symbol(actor.systemImage ?? "circle"))
            Text(change.text + (count > 1 ? " (\(count) times)" : ""))
                .foregroundStyle(ColorRole.text.color)
                + Text("  \(actor.text) · \(moment(change.time, in: locale))")
                .foregroundStyle(ColorRole.trackerTextSecondary.color)
        }
        .font(TrackerMetrics.current.valueFont.font)
        .fixedSize(horizontal: false, vertical: true)
        .help(fullMoment(change.time, in: locale))
        .accessibilityElement(children: .combine)
    }
}

/// Shows more of the timeline.
private struct TimelineButton: View {
    let title: String
    let icon: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: TrackerMetrics.current.iconSpacing) {
                TaskPropertyIconView(.symbol(icon))
                Text(title)
                    .font(TrackerMetrics.current.valueFont.font)
                    .foregroundStyle(ColorRole.trackerTextSecondary.color)
            }
        }
        .buttonStyle(TrackerButtonStyle())
        .padding(.leading, -Spacing.medium)  // The icon lines up with those of the changes.
    }
}

/// One Comment: who wrote it and when, over its text, which is edited in place.
private struct TimelineComment: View {
    let comment: TimelineItem
    let model: TaskPageModel
    @State private var isHovered = false
    @FocusState private var isFocused: Bool

    var body: some View {
        let actor = ActorMarker.pill(for: comment)
        VStack(alignment: .leading, spacing: Spacing.small) {
            HStack(spacing: TrackerMetrics.current.iconSpacing) {
                TaskPropertyIconView(.symbol(actor.systemImage ?? "circle"))
                Text(actor.text)
                    .font(TrackerMetrics.current.headerFont.font)
                    .foregroundStyle(ColorRole.text.color)
                Text(moment(comment.time, in: model.locale) + (comment.editedAt == nil ? "" : " · edited"))
                    .font(TrackerMetrics.current.valueFont.font)
                    .foregroundStyle(ColorRole.trackerTextSecondary.color)
                    .help(fullMoment(comment.time, in: model.locale))
                Spacer(minLength: Spacing.medium)
                if !model.isEditing(comment.id) { TaskPageMoreMenu(isShown: isHovered) { actions } }
            }
            .lineLimit(1)
            if model.isEditing(comment.id) { editor } else { MarkdownView(markdown: comment.text) }
        }
        .modifier(CommentCard(isFocused: isFocused))
        .onHover { isHovered = $0 }
        .contextMenu { actions }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Comment by \(actor.text)")
    }

    @ViewBuilder private var actions: some View {
        Button("Edit", systemImage: "pencil") {
            model.edit(comment.id)
            isFocused = true
        }
        Button("Copy Text", systemImage: "doc.on.doc") { copy(comment.text) }
        Divider()
        Button("Delete", systemImage: "trash", role: .destructive) {
            _Concurrency.Task { await model.delete(comment.id) }
        }
    }

    private var editor: some View {
        VStack(alignment: .leading, spacing: Spacing.small) {
            CommentField(
                prompt: "Comment",
                text: Binding { model.text(ofComment: comment.id) } set: { model.setText($0, ofComment: comment.id) },
                focus: $isFocused
            ) {
                isFocused = false
                model.leaveEditing(comment.id)
            }
            if model.isChangedElsewhere(comment.id) {
                Text("Changed elsewhere while you were typing. Saving replaces that version.")
                    .font(TextRole.callout.font)
                    .foregroundStyle(ColorRole.trackerTextSecondary.color)
            }
            HStack(spacing: Spacing.medium) {
                Spacer()
                Button("Cancel", action: cancel)
                SendButton(title: "Save", isFocused: isFocused) {
                    _Concurrency.Task { await model.save(comment.id) }
                }
                .disabled(!model.canSave(comment.id))
            }
        }
        .task { isFocused = true }
    }

    private func cancel() {
        isFocused = false
        model.cancelEditing(comment.id)
    }

    private func copy(_ text: String) {
        #if os(macOS)
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        #else
        UIPasteboard.general.string = text
        #endif
    }
}

/// The field for the next Comment. What is in it stays on this device until it is sent.
private struct NewComment: View {
    @Bindable var model: TaskPageModel
    @FocusState private var isFocused: Bool

    /// Whether it is just a line that invites to write, so that an empty page stays quiet.
    private var isIdle: Bool { !isFocused && !model.canAddComment }

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.small) {
            HStack(alignment: .firstTextBaseline, spacing: TrackerMetrics.current.iconSpacing) {
                TaskPropertyIconView(.symbol("text.bubble"))
                CommentField(prompt: "Write a Comment…", text: $model.newComment, focus: $isFocused) {
                    isFocused = false
                }
            }
            if !isIdle {
                HStack {
                    Spacer()
                    SendButton(title: "Comment", isFocused: isFocused) {
                        _Concurrency.Task { await model.addComment() }
                    }
                    .disabled(!model.canAddComment)
                }
            }
        }
        .modifier(CommentCard(isFocused: isFocused, isPlain: isIdle))
        .contentShape(Rectangle())
        .onTapGesture { isFocused = true }
    }
}

/// Sends what is in the field: a click or, while the user is typing there, `⌘Return`.
private struct SendButton: View {
    let title: String
    let isFocused: Bool
    let action: () -> Void

    var body: some View {
        // Several fields can be open; the keys mean the one with the focus.
        Button(title, action: action)
            .buttonStyle(.borderedProminent)
            .keyboardShortcut(isFocused ? KeyboardShortcut(.return, modifiers: .command) : nil)
            .help("\(title) (⌘↩)")
    }
}

/// The surface of a Comment.
private struct CommentCard: ViewModifier {
    let isFocused: Bool
    /// Leaves the frame and its room out.
    var isPlain = false

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: Radius.card)
        content
            .padding(isPlain ? 0 : Spacing.large)
            .frame(maxWidth: .infinity, alignment: .leading)
            .overlay {
                shape.strokeBorder(isFocused ? AnyShapeStyle(.tint) : AnyShapeStyle(ColorRole.trackerBorder.color))
                    .opacity(isPlain ? 0 : 1)
                    .allowsHitTesting(false)
            }
    }
}

/// A text of several lines that grows with what is typed.
private struct CommentField: View {
    let prompt: String
    @Binding var text: String
    let focus: FocusState<Bool>.Binding
    let leave: () -> Void

    var body: some View {
        // Laid out like the editor, which gets its height from it.
        Text(text.isEmpty ? prompt : text + " ")
            .font(TextRole.body.font)
            .lineSpacing(MarkdownStyle.lineSpacing)
            .foregroundStyle(ColorRole.trackerTextSecondary.color)
            .opacity(text.isEmpty ? 1 : 0)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .topLeading)
            .accessibilityHidden(true)
            .overlay {
                TextEditor(text: $text)
                    .font(TextRole.body.font)
                    .lineSpacing(MarkdownStyle.lineSpacing)
                    .scrollContentBackground(.hidden)
                    .scrollDisabled(true)
                    .padding(.horizontal, -Self.editorInset.width)
                    .padding(.vertical, -Self.editorInset.height)
                    .focused(focus)
                    .onKeyPress(.escape) {
                        leave()
                        return .handled
                    }
                    .accessibilityLabel(prompt)
            }
    }

    /// The room the text view keeps around its text.
    #if os(macOS)
    private static let editorInset = CGSize(width: 5, height: 0)
    #else
    private static let editorInset = CGSize(width: 5, height: 8)
    #endif
}
