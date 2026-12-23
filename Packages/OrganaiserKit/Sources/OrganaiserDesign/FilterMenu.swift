import OrganaiserCore
import SwiftUI

/// The menu that adds a filter or edits a part of one. The field keeps the focus: typing filters, the arrow keys and
/// Return choose, Backspace in the empty field goes back, left and right there go to the next part of the filter.
public struct FilterMenu: View {
    private let model: FilterMenuModel
    /// What the menu showed last: it keeps that while it fades out.
    @State private var last: Shown?
    /// Where the pointer was last seen: entries that move under a resting pointer are not highlighted.
    @State private var pointer: CGPoint?
    @FocusState private var isFieldFocused: Bool
    @ScaledMetric(relativeTo: .body) private var rowHeight = max(TrackerMetrics.current.minimumTarget, 28)

    private static let width: CGFloat = 272
    private static let mostRows = 10

    public init(_ model: FilterMenuModel) {
        self.model = model
    }

    /// What is on the screen at one time.
    private struct Shown: Equatable {
        let prompt: String
        let text: String
        let entries: [FilterMenuModel.Entry]
        let highlightedID: FilterMenuModel.Entry.ID?
        let asksForDay: Bool
        let emptyText: String

        @MainActor
        init(_ model: FilterMenuModel) {
            prompt = model.prompt
            text = model.text
            entries = model.entries
            highlightedID = model.highlightedID
            asksForDay = model.asksForDay
            emptyText = model.emptyText
        }
    }

    public var body: some View {
        let now = model.step == nil ? nil : Shown(model)
        let shown = now ?? last ?? Shown(model)
        VStack(spacing: 0) {
            field(shown)
            Divider()
            if shown.entries.isEmpty {
                Text(shown.emptyText)
                    .font(TrackerMetrics.current.titleFont.font)
                    .foregroundStyle(ColorRole.trackerTextSecondary.color)
                    .frame(maxWidth: .infinity, minHeight: rowHeight + 2 * Spacing.xSmall)
            } else {
                list(shown)
            }
            if shown.asksForDay && shown.text.isEmpty {
                Divider()
                calendar
            }
        }
        .frame(width: Self.width)
        .onChange(of: now, initial: true) { _, now in
            if let now { last = now }
        }
        .defaultFocus($isFieldFocused, true)
        // As the menu appears its window may not take the focus yet.
        .task { isFieldFocused = true }
        .task(id: model.text) { await model.readDays() }
    }

    private func field(_ shown: Shown) -> some View {
        TextField(shown.prompt, text: Binding { model.text } set: { model.edit($0) })
            .textFieldStyle(.plain)
            .font(TrackerMetrics.current.titleFont.font)
            .padding(.horizontal, Spacing.large)
            .frame(minHeight: rowHeight + Spacing.medium)
            .focused($isFieldFocused)
            .onKeyPress(.upArrow) { moveHighlight(by: -1) }
            .onKeyPress(.downArrow) { moveHighlight(by: 1) }
            .onKeyPress(.leftArrow) { movePart(by: -1) }
            .onKeyPress(.rightArrow) { movePart(by: 1) }
            .onKeyPress(.delete) { model.text.isEmpty && model.back() ? .handled : .ignored }
            .onSubmit { chooseHighlighted() }
    }

    private func list(_ shown: Shown) -> some View {
        ScrollViewReader { scroll in
            ScrollView {
                LazyVStack(spacing: 0) {
                    let hasIcons = shown.entries.contains { $0.icon != nil }
                    ForEach(shown.entries) { entry in
                        row(entry, isHighlighted: entry.id == shown.highlightedID, keepsIconRoom: hasIcons)
                    }
                }
                .padding(Spacing.xSmall)
            }
            .scrollBounceBehavior(.basedOnSize)
            .frame(height: rowHeight * CGFloat(min(shown.entries.count, Self.mostRows)) + 2 * Spacing.xSmall)
            .onChange(of: shown.highlightedID, initial: true) { _, id in
                if let id { scroll.scrollTo(id) }
            }
        }
    }

    private func row(_ entry: FilterMenuModel.Entry, isHighlighted: Bool, keepsIconRoom: Bool) -> some View {
        Button {
            model.choose(entry)
            isFieldFocused = true  // A click takes the focus from the field, which the next value needs.
        } label: {
            MenuEntryLabel(
                icon: entry.icon.map { TaskPropertyIcon($0) }, keepsIconRoom: keepsIconRoom, name: entry.name,
                detail: entry.detail, isCurrent: entry.isSelected, isHighlighted: isHighlighted, height: rowHeight)
        }
        .buttonStyle(.plain)
        .focusable(false)
        .onContinuousHover(coordinateSpace: .global) { phase in
            guard case .active(let location) = phase else { return }
            if let pointer, pointer != location { model.highlight(entry.id) }
            pointer = location
        }
        .accessibilityAddTraits(entry.isSelected ? .isSelected : [])
        .id(entry.id)
    }

    private var calendar: some View {
        DatePicker(
            "Day",
            selection: Binding {
                (model.chosenDay ?? Day(containing: .now, in: .current)).start(in: .current)
            } set: { date in
                model.choose(Day(containing: date, in: .current))
            },
            displayedComponents: .date
        )
        .datePickerStyle(.graphical)
        .labelsHidden()
        .padding(Spacing.medium)
    }

    private func moveHighlight(by step: Int) -> KeyPress.Result {
        model.moveHighlight(by: step)
        return .handled
    }

    /// Only in the empty field: otherwise the keys move the cursor.
    private func movePart(by offset: Int) -> KeyPress.Result {
        guard model.text.isEmpty else { return .ignored }
        model.movePart(by: offset)
        return .handled
    }

    private func chooseHighlighted() {
        _Concurrency.Task {
            await model.readDays()  // Return may come before the text was read as a date.
            model.chooseHighlighted()
            isFieldFocused = true
        }
    }
}

extension View {
    /// Shows the filter menu here while it stands at `place`.
    public func filterMenu(
        _ menu: FilterMenuModel?, at place: FilterMenuModel.Place, close: @escaping () -> Void
    ) -> some View {
        modifier(FilterMenuPopover(menu: menu?.place == place ? menu : nil, close: close))
    }
}

private struct FilterMenuPopover: ViewModifier {
    let menu: FilterMenuModel?
    let close: () -> Void
    /// Stays while the popover fades out.
    @State private var last: FilterMenuModel?

    func body(content: Content) -> some View {
        content
            .onChange(of: menu.map(ObjectIdentifier.init), initial: true) {
                if let menu { last = menu }
            }
            .popover(isPresented: Binding {
                menu != nil
            } set: {
                if !$0, menu != nil { close() }
            }, arrowEdge: .bottom) {
                if let menu = menu ?? last {
                    FilterMenu(menu).id(ObjectIdentifier(menu)).presentationCompactAdaptation(.popover)
                }
            }
    }
}
