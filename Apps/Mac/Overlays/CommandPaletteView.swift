import OrganaiserCore
import OrganaiserDesign
import SwiftUI

/// The command palette and every list to choose from (`pick()` of the redesign prototype): what its actions are for, a
/// field, and what was found. What it offers and does is decided in `CommandPaletteModel`.
struct CommandPaletteView: View {
    @Bindable var palette: CommandPaletteModel
    /// How high the whole panel may be.
    let mostHeight: CGFloat
    @State private var listHeight: CGFloat = 0
    @FocusState private var isFieldFocused: Bool

    /// `.res`
    private static let mostListHeight: CGFloat = 380
    /// Of the field and of what the actions are for.
    private static let headHeight: CGFloat = 84
    private static let listPadding = Spacing.small

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            subject
            field
            if palette.sections.isEmpty {
                Text("Nothing found")
                    .font(TextRole.body.font)
                    .foregroundStyle(ColorRole.textSecondary.color)
                    .frame(maxWidth: .infinity, minHeight: 73)
                    .padding(Self.listPadding)
            } else {
                list
            }
        }
        .defaultFocus($isFieldFocused, true)
        .task { isFieldFocused = true }
        .task { await palette.followUpdates() }
        .accessibilityLabel(AppAction.commandPalette.name)
    }

    /// `.ctx`
    @ViewBuilder private var subject: some View {
        if let text = palette.context ?? palette.notice {
            Text(text)
                .font(TextRole.callout.font)
                .foregroundStyle(ColorRole.textSecondary.color)
                .lineLimit(1)
                .frame(height: 19)
                .padding(.horizontal, 18)
                .padding(.top, Spacing.mediumPlus)
        }
    }

    private var field: some View {
        TextField(palette.prompt, text: $palette.text, prompt: .panelPrompt(palette.prompt))
            .textFieldStyle(.plain)
            .font(PanelFont.field)
            .foregroundStyle(ColorRole.text.color)
            .autocorrectionDisabled()
            .padding(.horizontal, 18)
            .frame(height: 55)
            .edgeLine(.bottom)
            .focused($isFieldFocused)
            .onKeyPress(.upArrow) { moveHighlight(by: -1) }
            .onKeyPress(.downArrow) { moveHighlight(by: 1) }
            .onKeyPress(.delete) { palette.deleteBackward() ? .handled : .ignored }
            .onSubmit { _Concurrency.Task { await palette.chooseHighlighted() } }
    }

    private var list: some View {
        // Asked once for all rows: they are put together anew each time.
        let (sections, highlightedID) = (palette.sections, palette.highlightedID)
        return ScrollViewReader { scroll in
            ScrollView {
                // Not lazy: there are few rows, and the first one to show can be any of them.
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(sections) { section in
                        if let title = section.title { header(title, isFirst: section == sections.first) }
                        ForEach(section.entries) { row($0, isHighlighted: $0.id == highlightedID) }
                    }
                }
                .padding(.horizontal, Self.listPadding)
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { listHeight = $0 }
            }
            // Margins, not padding: a row scrolled to then keeps its distance from the edge.
            .contentMargins(.vertical, Self.listPadding, for: .scrollContent)
            .scrollBounceBehavior(.basedOnSize)
            .frame(height: min(
                listHeight + 2 * Self.listPadding, Self.mostListHeight, max(mostHeight - Self.headHeight, 100)))
            .onChange(of: highlightedID, initial: true) { _, id in
                // Back at the first entry the title above it shows too.
                let first = palette.sections.first  // Those of now, not of the last drawing.
                if let first, id == first.entries.first?.id, first.title != nil {
                    scroll.scrollTo(Self.top, anchor: .top)
                } else if let id {
                    scroll.scrollTo(id)
                }
            }
        }
    }

    private static let top = "top"

    /// `.res h4`
    private func header(_ title: String, isFirst: Bool) -> some View {
        Text(title)
            .font(PanelFont.group)
            .foregroundStyle(ColorRole.textSecondary.color)
            .lineLimit(1)
            .frame(height: 19)
            .padding(.horizontal, Spacing.mediumPlus)
            .padding(.top, Spacing.medium)
            .padding(.bottom, 3)
            .accessibilityAddTraits(.isHeader)
            .id(isFirst ? Self.top : title)
    }

    private func row(_ entry: CommandPaletteModel.Entry, isHighlighted: Bool) -> some View {
        Button {
            _Concurrency.Task { await palette.choose(entry.id) }
        } label: {
            CommandPaletteRow(
                entry: entry, statuses: palette.statuses, savedViews: palette.savedViews,
                isHighlighted: isHighlighted)
        }
        .buttonStyle(.plain)
        .focusable(false)
        .accessibilityAddTraits(entry.isCurrent ? .isSelected : [])
        .id(entry.id)
    }

    private func moveHighlight(by step: Int) -> KeyPress.Result {
        palette.moveHighlight(by: step)
        return .handled
    }
}

/// `.row`. The pointer over it does not move the highlight.
private struct CommandPaletteRow: View {
    let entry: CommandPaletteModel.Entry
    let statuses: [Status]
    let savedViews: [SavedView]
    let isHighlighted: Bool
    @State private var isHovered = false
    @ScaledMetric(relativeTo: .body) private var height: CGFloat = 36

    var body: some View {
        HStack(spacing: Spacing.mediumPlus) {
            TaskPropertyIconView(icon, color: .textSecondary)
                .frame(width: 16)  // Some icons are wider, the titles start in one line.
            Text(entry.title).foregroundStyle(ColorRole.text.color)
            Spacer(minLength: 0)
            if let detail = entry.detail { small(detail) }
            if let keys = entry.keys { small(keys) }
            if entry.isCurrent { AppIcon("checkmark").foregroundStyle(ColorRole.textSecondary.color) }
        }
        .font(TextRole.body.font)
        .lineLimit(1)
        .padding(.horizontal, Spacing.mediumPlus)
        .frame(maxWidth: .infinity, minHeight: height, maxHeight: height, alignment: .leading)
        .rowSurface(isOn: isHighlighted, isHovered: isHovered)
        .contentShape(Rectangle())
        .onHover { isHovered = $0 }
    }

    private func small(_ text: String) -> some View {
        Text(text)
            .font(TextRole.callout.font)
            .foregroundStyle(ColorRole.textSecondary.color)
            .fixedSize()
    }

    private var icon: TaskPropertyIcon {
        switch entry.target {
        case .action(let action): TaskPropertyIcon(action)
        case .task: .symbol(Area.tracker.systemImage)
        case .note: .symbol(Area.notes.systemImage)
        case .event: .symbol(Area.calendar.systemImage)
        case .epic: .symbol(TrackerSidebarContent.epics.systemImage)
        case .settings(let page): .symbol(page.systemImage)
        case .view(let view):
            .symbol(entry.sprintPhase?.systemImage
                ?? TrackerSidebarContent.view(view, projects: [], savedViews: savedViews).systemImage)
        case .value(let choice): TaskPropertyIcon(choice, statuses: statuses)
        case .option: .symbol(entry.systemImage ?? "folder")
        }
    }
}
