import OrganaiserCore
import OrganaiserDesign
import SwiftUI

/// The card in the corner of the screen (`.card` of `prototype/organaiser-panel.prototype.html`): the Notes whose text
/// or Proposals arrived after the panel was closed. It takes no keys, so everything in it is a click.
struct LateResultsView: View {
    let panel: DictationPanelModel

    static let width: CGFloat = 348

    @State private var isHovered = false

    private var late: LateResultsModel { panel.late }

    var body: some View {
        if !late.pages.isEmpty { card.frame(width: Self.width, alignment: .top) }
    }

    private var card: some View {
        VStack(spacing: 0) {
            HStack(spacing: Spacing.medium) {
                Text(title)
                    .font(TextRole.callout.font)
                    .foregroundStyle(ColorRole.textSecondary.color)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Button(action: late.close) { AppIcon("xmark").scaleEffect(14 / 16) }
                    .buttonStyle(IconButtonStyle())
                    .accessibilityLabel("Close")
            }
            .padding(EdgeInsets(top: 8, leading: 14, bottom: 0, trailing: 8))
            ForEach(late.pages, id: \.noteID) { page in
                LateNote(page: page, panel: panel)
                    .padding(.top, page.noteID == late.pages.first?.noteID ? 0 : 6)
                    .overlay(alignment: .top) {
                        if page.noteID != late.pages.first?.noteID { Color.clear.frame(height: 1).edgeLine(.top) }
                    }
            }
            if late.countLeft > 1 {
                HStack {
                    Spacer(minLength: 0)
                    Button("Add all", action: late.addAll).buttonStyle(AppButtonStyle(isQuiet: true))
                }
                .padding(.horizontal, Spacing.mediumPlus)
                .padding(.vertical, Spacing.medium)
                .edgeLine(.top)
            }
        }
        .padding(1)
        .popSurface()
        .hoversAnywhere { isHovered = $0 }
        .task(id: Leaving(notes: late.pages.map(\.noteID), isDone: late.isAllAdded, isHovered: isHovered)) {
            await leave()
        }
        .onAppear { AccessibilityNotification.Announcement(title).post() }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Dictation")
    }

    private var title: String {
        if late.isAllAdded { return "All added" }
        return late.pages.count > 1 ? "\(late.pages.count) notes are ready" : "Your note is ready"
    }

    private struct Leaving: Hashable {
        let notes: [Note.ID]
        let isDone: Bool
        let isHovered: Bool
    }

    /// Everything on it is under the Notes, so it goes away by itself, but not under the pointer.
    private func leave() async {
        guard !isHovered else { return }
        try? await _Concurrency.Task.sleep(for: late.isAllAdded ? .seconds(1.8) : .seconds(14))
        if !_Concurrency.Task.isCancelled { late.close() }
    }
}

/// One Note on the card with the first things found in it.
private struct LateNote: View {
    let page: NotePageModel
    let panel: DictationPanelModel

    private static let mostRows = 3

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button { panel.open(page) } label: { header }
                .buttonStyle(CardRowButtonStyle(radius: 0))
                .accessibilityHint("Opens the note")
            if !page.found.rows.isEmpty {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(page.found.rows.prefix(Self.mostRows)) { row in
                        LateRow(content: NoteFindingContent(
                            row, noteProjectKey: page.project?.key, days: .current())) {
                                if !row.isAdded { panel.late.add(row.id, in: page) }
                            }
                    }
                    if page.found.rows.count > Self.mostRows {
                        Text("\(page.found.rows.count - Self.mostRows) more in the note")
                            .font(TextRole.callout.font)
                            .foregroundStyle(ColorRole.textSecondary.color)
                            .padding(EdgeInsets(top: 2, leading: 36, bottom: 4, trailing: 10))
                    }
                }
                .padding(.horizontal, Spacing.xSmall)
                .padding(.bottom, 6)
            }
        }
    }

    /// What is missing says more than the start of the text.
    private var summary: String { page.dictation.problem?.message ?? NoteSnippet.text(of: page.body) }

    private var header: some View {
        HStack(alignment: .top, spacing: Spacing.mediumPlus) {
            AppIcon(.note)
                .foregroundStyle(ColorRole.textSecondary.color)
                .padding(.top, Spacing.tiny)
            VStack(alignment: .leading, spacing: 0) {
                Text(page.title)
                    .lineHeight(adding: 4)
                    .font(PanelFont.cardTitle)
                    .foregroundStyle(ColorRole.text.color)
                if !summary.isEmpty {
                    Text(summary)
                        .lineHeight(adding: 4)
                        .font(TextRole.callout.font)
                        .foregroundStyle(ColorRole.textSecondary.color)
                }
            }
            .lineLimit(1)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(EdgeInsets(top: 5, leading: 14, bottom: 8, trailing: 14))
    }
}

/// A Task or an Event on the card. Under the pointer it says what a click does.
private struct LateRow: View {
    let content: NoteFindingContent
    let add: () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: add) {
            HStack(spacing: Spacing.mediumPlus) {
                AppIcon(content.systemImage).foregroundStyle(ColorRole.textSecondary.color)
                Text(content.title)
                    .font(TextRole.body.font)
                    .foregroundStyle((content.isAdded ? ColorRole.textSecondary : .text).color)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Group {
                    if isHovered, !content.isAdded {
                        Text("Add").foregroundStyle(ColorRole.accent.color)
                    } else {
                        Text(content.detail).foregroundStyle(ColorRole.textSecondary.color)
                    }
                }
                .font(TextRole.callout.font)
                .fixedSize()
            }
            .lineLimit(1)
            .padding(.horizontal, Spacing.mediumPlus)
            .frame(minHeight: 32)
        }
        .buttonStyle(CardRowButtonStyle(radius: Radius.control))
        .hoversAnywhere { isHovered = $0 }
        .accessibilityHint(content.isAdded ? "" : "Adds it")
    }
}

/// A row that is soft under the pointer, in a window that never has the keyboard.
private struct CardRowButtonStyle: ButtonStyle {
    let radius: CGFloat
    @State private var isHovered = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .rowSurface(isOn: configuration.isPressed, isHovered: isHovered, radius: radius)
            .contentShape(Rectangle())
            .hoversAnywhere { isHovered = $0 }
    }
}
