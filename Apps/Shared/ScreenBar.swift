import OrganaiserCore
import OrganaiserDesign
import SwiftUI

extension View {
    /// Names a screen and gives it tools: on the Mac in the bar of the redesign prototype (`.bar`), on the iPhone in
    /// the system's navigation bar.
    func screenBar(_ title: String, subtitle: String = "") -> some View {
        screenBar(title, subtitle: subtitle) { EmptyView() }
    }

    /// - Parameter tools: `IconButton`s and the like for this screen only. On the Mac they stand before the commands,
    ///   dictation and create buttons, which every screen has.
    func screenBar(
        _ title: String, subtitle: String = "", @ViewBuilder tools: () -> some View
    ) -> some View {
        #if os(macOS)
        VStack(spacing: 0) {
            ScreenBar(title: title, subtitle: subtitle, tools: tools())
            frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .background(ColorRole.background.color)
        #else
        navigationTitle(title)
            .toolbar { ToolbarItemGroup { tools() } }
        #endif
    }
}

#if os(macOS)
/// What the buttons at the end of every bar do. `MacShell` sets it.
struct BarActions {
    var showCommands: () -> Void = {}
    var dictate: () -> Void = {}
    /// Creates what the shown screen is about: a Note, an Event or a Task.
    var create: () -> Void = {}
    /// Leaves a screen that was opened over an Area; nil on the Area's own screen.
    var goBack: (() -> Void)?
}

extension EnvironmentValues {
    @Entry var barActions = BarActions()
}

/// The bar on top of a screen (`.bar`): 44 points with a line below. It moves the window.
struct ScreenBar<Tools: View>: View {
    let title: String
    let subtitle: String
    let tools: Tools
    @Environment(\.barActions) private var actions

    static var height: CGFloat { 44 }

    var body: some View {
        HStack(spacing: Spacing.small) {
            if let goBack = actions.goBack {
                IconButton("Back", systemImage: "chevron.left", action: goBack)
                    .padding(.leading, -Spacing.small)
            }
            Text(title)
                .font(TextRole.headline.font)
                .fontWeight(.semibold)
                .foregroundStyle(ColorRole.text.color)
                .accessibilityAddTraits(.isHeader)
            Text(subtitle)
                .font(TextRole.callout.font)
                .foregroundStyle(ColorRole.textSecondary.color)
            Spacer(minLength: Spacing.medium)
            tools
            IconButton("Commands", systemImage: "magnifyingglass", help: "Commands (⌘K)", action: actions.showCommands)
            IconButton("Dictate", systemImage: "mic", help: "Dictate (⇧Q)", action: actions.dictate)
            IconButton("Create", systemImage: "plus", help: "Create (C)", action: actions.create)
        }
        .lineLimit(1)
        .padding(.leading, Spacing.xLarge)
        .padding(.trailing, Spacing.large)
        .frame(height: Self.height)
        .background {
            Rectangle().fill(.clear).contentShape(Rectangle()).gesture(WindowDragGesture())
        }
        .edgeLine(.bottom)
    }
}
#endif
