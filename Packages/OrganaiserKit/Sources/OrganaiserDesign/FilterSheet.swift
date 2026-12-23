#if os(iOS)
import OrganaiserCore
import SwiftUI

/// The iPhone's `FilterMenu`: one sheet that adds a filter or edits a part of one. It goes from the property to the
/// values in place, and stays for more values until the user is done.
public struct FilterSheet: View {
    private let model: FilterMenuModel
    private let close: () -> Void
    /// What the sheet showed last: it keeps that while it goes away.
    @State private var last: FilterMenuContent
    @ScaledMetric(relativeTo: .body) private var rowHeight: CGFloat = FilterSheet.baseRowHeight

    private static let baseRowHeight: CGFloat = 48

    public init(_ model: FilterMenuModel, close: @escaping () -> Void) {
        self.model = model
        self.close = close
        _last = State(initialValue: FilterMenuContent(model))
    }

    public var body: some View {
        let now = model.step == nil ? nil : FilterMenuContent(model)
        let shown = now ?? last
        MenuSheet(
            shown.title, height: CGFloat(shown.entries.count + 2) * Self.baseRowHeight,
            keepsHeight: !shown.text.isEmpty, back: shown.canGoBack ? { model.back() } : nil, done: close
        ) {
            if shown.offersSearch {
                SheetField(
                    prompt: shown.sheetPrompt, text: Binding { model.text } set: { model.edit($0) },
                    choose: chooseHighlighted)
            }
            ForEach(shown.entries) { row($0) }
            if shown.entries.isEmpty {
                Text(shown.emptyText)
                    .font(TextRole.body.font)
                    .foregroundStyle(ColorRole.trackerTextSecondary.color)
                    .frame(maxWidth: .infinity, minHeight: rowHeight)
            }
            if shown.asksForDay && shown.text.isEmpty {
                MenuCalendar(day: model.chosenDay) { model.choose($0) }
                    .padding(Spacing.medium)
                    .padding(.bottom, Spacing.medium)
            }
        }
        .onChange(of: now) { _, now in
            if let now { last = now }
        }
        .task(id: model.text) { await model.readDays() }
    }

    private func row(_ entry: FilterMenuModel.Entry) -> some View {
        Button { model.choose(entry) } label: {
            SheetEntryLabel(
                icon: entry.icon.map { TaskPropertyIcon($0) }, name: entry.name, detail: entry.detail,
                isCurrent: entry.isSelected, height: rowHeight)
        }
        .buttonStyle(TrackerRowButtonStyle())
        .accessibilityAddTraits(entry.isSelected ? .isSelected : [])
    }

    private func chooseHighlighted() {
        _Concurrency.Task {
            await model.readDays()  // Return may come before the text was read as a date.
            model.chooseHighlighted()
        }
    }
}

/// The iPhone's `DisplayOptionsMenu`: a sheet.
public struct DisplayOptionsSheet: View {
    private let options: ViewOptionsModel
    @Environment(\.dismiss) private var dismiss

    public init(_ options: ViewOptionsModel) {
        self.options = options
    }

    public var body: some View {
        MenuSheet("Display Options", height: 620, done: { dismiss() }, content: { DisplayOptionsMenu(options) })
    }
}
#endif
