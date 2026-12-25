import OrganaiserCore
import OrganaiserDesign
import SwiftUI

/// What a screen shows when there is nothing in it (`.empty` in the redesign prototype): one quiet sentence, and a
/// button if something can be done about it.
struct EmptyMessage<Actions: View>: View {
    private let text: String
    private let actions: Actions

    init(_ text: String, @ViewBuilder actions: () -> Actions) {
        self.text = text
        self.actions = actions()
    }

    var body: some View {
        VStack(spacing: 10) {
            Text(text)
                .foregroundStyle(ColorRole.textSecondary.color)
                .multilineTextAlignment(.center)
            actions
        }
        .frame(maxWidth: 420, maxHeight: .infinity)
        .padding(Spacing.xLarge)
        .frame(maxWidth: .infinity)
    }
}

extension EmptyMessage where Actions == EmptyView {
    init(_ text: String) { self.init(text) { EmptyView() } }
}

extension View {
    /// Gives the keys and the command palette the actions of a screen outside the Tracker while it is shown.
    func offersActions(of screen: any ScreenActions) -> some View {
        modifier(OffersActions(screen: screen))
    }
}

private struct OffersActions: ViewModifier {
    let screen: any ScreenActions
    @Environment(TaskActionsModel.self) private var actions: TaskActionsModel?

    func body(content: Content) -> some View {
        content.onAppear { actions?.screen = screen }
    }
}

#if os(macOS)
/// One-line rows from the top of the screen (`.row`), of which one is highlighted. It stays in sight when the keys
/// move it.
struct RowList<Item: Identifiable, Row: View>: View {
    let items: [Item]
    let highlighted: Item.ID?
    @ViewBuilder let row: (Item) -> Row

    var body: some View {
        ScrollViewReader { scroll in
            ScrollView {
                LazyVStack(spacing: 0) { ForEach(items) { row($0).id($0.id) } }
                    .padding(Spacing.medium)
            }
            .onChange(of: highlighted) { _, id in
                if let id { scroll.scrollTo(id) }
            }
        }
    }
}

/// `.row`: 36 points, with buttons at the end for the row under the pointer or the highlight.
struct ListRow<Content: View, Buttons: View>: View {
    let isHighlighted: Bool
    let highlight: () -> Void
    @ViewBuilder let content: Content
    @ViewBuilder let buttons: Buttons
    @State private var isHovered = false

    var body: some View {
        HStack(spacing: Spacing.mediumPlus) {
            content
            if isHovered || isHighlighted { HStack(spacing: Spacing.small) { buttons } }
        }
        .lineLimit(1)
        .padding(.horizontal, Spacing.mediumPlus)
        .frame(minHeight: 36)
        .rowSurface(isOn: isHighlighted, isHovered: isHovered, radius: 7)
        .contentShape(Rectangle())
        .onHover { isHovered = $0 }
        .onTapGesture(perform: highlight)
    }
}
#endif

#if os(iOS)
extension View {
    /// The color of the window of the redesign behind a list, in place of the black of the system.
    func screenBackground() -> some View {
        scrollContentBackground(.hidden).background(ColorRole.background.color)
    }
}
#endif

extension View {
    /// The background of a page. On the iPhone it reaches the edges of the screen, also behind the keyboard, whose bar
    /// and round corners show what is there.
    func pageBackground() -> some View {
        #if os(macOS)
        background(ColorRole.background.color)
        #else
        background { ColorRole.background.color.ignoresSafeArea() }
        #endif
    }
}
