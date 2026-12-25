import OrganaiserCore
import SwiftUI

/// The menu that adds a filter or edits a part of one. The field keeps the focus: typing filters, the arrow keys and
/// Return choose, Backspace in the empty field goes back, left and right there go to the next part of the filter.
public struct FilterMenu: View {
    private let model: FilterMenuModel
    /// What the menu showed last: it keeps that while it fades out.
    @State private var last: FilterMenuContent?
    @FocusState private var isFieldFocused: Bool
    @ScaledMetric(relativeTo: .body) private var rowHeight = max(TrackerMetrics.current.minimumTarget, 28)

    private static let width: CGFloat = 272

    public init(_ model: FilterMenuModel) {
        self.model = model
    }

    public var body: some View {
        let now = model.step == nil ? nil : FilterMenuContent(model)
        let shown = now ?? last ?? FilterMenuContent(model)
        VStack(spacing: 0) {
            MenuField(
                prompt: shown.prompt, text: Binding { model.text } set: { model.edit($0) }, rowHeight: rowHeight,
                moveHighlight: { model.moveHighlight(by: $0) }, choose: chooseHighlighted
            )
            .focused($isFieldFocused)
            .onKeyPress(.leftArrow) { movePart(by: -1) }
            .onKeyPress(.rightArrow) { movePart(by: 1) }
            .onKeyPress(.delete) { model.text.isEmpty && model.back() ? .handled : .ignored }
            Divider()
            list(shown)
            if shown.asksForDay && shown.text.isEmpty {
                Divider()
                MenuCalendar(day: model.chosenDay) { model.choose($0) }.padding(Spacing.medium)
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

    private func list(_ shown: FilterMenuContent) -> some View {
        let hasIcons = shown.entries.contains { $0.icon != nil }
        return MenuList(
            shown.entries, highlightedID: shown.highlightedID, emptyText: shown.emptyText, rowHeight: rowHeight,
            isCurrent: \.isSelected, highlight: { model.highlight($0) },
            choose: { entry in
                model.choose(entry)
                isFieldFocused = true  // A click takes the focus from the field, which the next value needs.
            },
            label: { entry in
                MenuEntryLabel(
                    icon: entry.icon.map { TaskPropertyIcon($0) }, keepsIconRoom: hasIcons, name: entry.name,
                    detail: entry.detail, isCurrent: entry.isSelected, isHighlighted: entry.id == shown.highlightedID,
                    height: rowHeight)
            })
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
    /// Shows the filter menu here while it stands at `place`. The iPhone has a sheet instead, `FilterSheet`.
    public func filterMenu(
        _ menu: FilterMenuModel?, at place: FilterMenuModel.Place, close: @escaping () -> Void
    ) -> some View {
        #if os(macOS)
        modifier(FilterMenuPopover(menu: menu?.place == place ? menu : nil, close: close))
        #else
        self
        #endif
    }
}

#if os(macOS)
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
                    FilterMenu(menu).id(ObjectIdentifier(menu))
                }
            }
    }
}
#endif
