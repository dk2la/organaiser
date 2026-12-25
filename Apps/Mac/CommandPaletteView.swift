import OrganaiserCore
import OrganaiserDesign
import SwiftUI

extension View {
    /// Shows the command palette over the whole window while it is open.
    func showsCommandPalette(_ palette: CommandPaletteModel) -> some View {
        modifier(CommandPaletteOverlay(palette: palette))
    }
}

/// It comes and goes without an animation: it is used by the keyboard, many times a day.
private struct CommandPaletteOverlay: ViewModifier {
    let palette: CommandPaletteModel

    func body(content: Content) -> some View {
        content.overlay {
            if palette.isOpen {
                GeometryReader { window in
                    ZStack(alignment: .top) {
                        // A click beside the palette closes it, and the pointer does not reach the Tasks.
                        Rectangle()
                            .fill(.clear)
                            .contentShape(Rectangle())
                            .onTapGesture { palette.close() }
                            .accessibilityHidden(true)
                        CommandPaletteView(palette: palette, maxListHeight: window.size.height * 0.55)
                            .padding(.top, window.size.height * 0.14)
                            .padding(.horizontal, Spacing.xxLarge)
                    }
                    .frame(maxWidth: .infinity)
                }
            }
        }
    }
}

/// The palette: what its actions are for, a field, and what was found. What it offers and does is decided in
/// `CommandPaletteModel`.
struct CommandPaletteView: View {
    @Bindable var palette: CommandPaletteModel
    let maxListHeight: CGFloat
    /// Where the pointer was last seen: entries that move under a resting pointer are not highlighted.
    @State private var pointer: CGPoint?
    @State private var listHeight: CGFloat = 0
    @FocusState private var isFieldFocused: Bool
    @ScaledMetric(relativeTo: .body) private var rowHeight: CGFloat = 32

    private static let width: CGFloat = 620

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Radius.sheet)
        VStack(alignment: .leading, spacing: 0) {
            subject
            field
            Divider()
            if palette.sections.isEmpty {
                Text("No matches")
                    .font(TextRole.body.font)
                    .foregroundStyle(ColorRole.trackerTextSecondary.color)
                    .frame(maxWidth: .infinity, minHeight: rowHeight + 2 * Spacing.medium)
            } else {
                list
            }
        }
        .frame(maxWidth: Self.width)
        .background(ColorRole.sheet.color)
        .clipShape(shape)
        .overlay { shape.strokeBorder(ColorRole.trackerBorder.color) }
        .compositingGroup()
        .shadow(radius: Spacing.xxLarge)
        .onExitCommand { palette.goBack() }
        .defaultFocus($isFieldFocused, true)
        .task { isFieldFocused = true }
        .task { await palette.followUpdates() }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(AppAction.commandPalette.name)
        .accessibilityAddTraits(.isModal)
    }

    @ViewBuilder private var subject: some View {
        if let text = palette.context ?? palette.notice {
            Text(text)
                .font(TextRole.callout.font)
                .foregroundStyle(ColorRole.trackerTextSecondary.color)
                .lineLimit(1)
                .padding(.horizontal, Spacing.medium)
                .padding(.vertical, Spacing.xSmall)
                .background(ColorRole.trackerHighlight.color, in: RoundedRectangle(cornerRadius: Radius.small))
                .padding([.horizontal, .top], Spacing.large)
        }
    }

    private var field: some View {
        TextField(palette.prompt, text: $palette.text)
            .textFieldStyle(.plain)
            .font(TextRole.title3.font)
            .autocorrectionDisabled()
            .padding(.horizontal, Spacing.xLarge)
            .padding(.vertical, Spacing.large)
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
                .padding(.horizontal, Spacing.medium)
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { listHeight = $0 }
            }
            // Margins, not padding: a row scrolled to then keeps its distance from the edge.
            .contentMargins(.vertical, Spacing.medium, for: .scrollContent)
            .scrollIndicators(.never)
            .scrollBounceBehavior(.basedOnSize)
            .frame(height: min(max(listHeight, rowHeight) + 2 * Spacing.medium, maxListHeight))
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

    private func header(_ title: String, isFirst: Bool) -> some View {
        Text(title)
            .font(TextRole.callout.font)
            .foregroundStyle(ColorRole.trackerTextSecondary.color)
            .padding(.horizontal, Spacing.medium)
            .padding(.top, isFirst ? Spacing.xSmall : Spacing.large)
            .padding(.bottom, Spacing.xSmall)
            .accessibilityAddTraits(.isHeader)
            .id(isFirst ? Self.top : title)
    }

    private func row(_ entry: CommandPaletteModel.Entry, isHighlighted: Bool) -> some View {
        Button {
            _Concurrency.Task { await palette.choose(entry.id) }
        } label: {
            CommandPaletteRow(
                entry: entry, statuses: palette.statuses, savedViews: palette.savedViews, isHighlighted: isHighlighted,
                height: rowHeight)
        }
        .buttonStyle(.plain)
        .focusable(false)
        .onContinuousHover(coordinateSpace: .global) { phase in
            guard case .active(let location) = phase else { return }
            if let pointer, pointer != location { palette.highlight(entry.id) }
            pointer = location
        }
        .accessibilityAddTraits(entry.isCurrent ? .isSelected : [])
        .id(entry.id)
    }

    private func moveHighlight(by step: Int) -> KeyPress.Result {
        palette.moveHighlight(by: step)
        return .handled
    }
}

private struct CommandPaletteRow: View {
    let entry: CommandPaletteModel.Entry
    let statuses: [Status]
    let savedViews: [SavedView]
    let isHighlighted: Bool
    let height: CGFloat

    var body: some View {
        HStack(spacing: Spacing.mediumPlus) {
            TaskPropertyIconView(icon)
                .frame(width: Spacing.xLarge)  // The symbols differ in width, the titles start in one line.
            if case .task(let found) = entry.target {
                secondary(found.task.key.description)
            }
            Text(entry.title).foregroundStyle(ColorRole.text.color)
            Spacer(minLength: Spacing.medium)
            if let detail = entry.detail { secondary(detail) }
            if let keys = entry.keys { secondary(keys) }
            if entry.isCurrent { Image(systemName: "checkmark").foregroundStyle(ColorRole.text.color) }
        }
        .font(TextRole.body.font)
        .lineLimit(1)
        .padding(.horizontal, Spacing.medium)
        .frame(maxWidth: .infinity, minHeight: height, maxHeight: height, alignment: .leading)
        .background {
            if isHighlighted {
                RoundedRectangle(cornerRadius: Radius.control).fill(ColorRole.trackerHighlight.color)
            }
        }
        .contentShape(Rectangle())
    }

    private func secondary(_ text: String) -> some View {
        Text(text)
            .font(TextRole.callout.font)
            .monospacedDigit()
            .foregroundStyle(ColorRole.trackerTextSecondary.color)
            .fixedSize()
    }

    private var icon: TaskPropertyIcon {
        switch entry.target {
        case .action(let action): TaskPropertyIcon(action)
        // The Status is the only one known here, so a Started one shows half full.
        case .task(let found): .status(StatusMark(found.status, in: [found.status]))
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
