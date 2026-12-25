import OrganaiserCore
import OrganaiserDesign
import SwiftUI

extension View {
    /// Shows the panels that open over the whole window. They come and go without an animation: they are used from the
    /// keyboard, many times a day.
    func showsPanels(of actions: TaskActionsModel) -> some View {
        overlay { PanelHost(actions: actions) }
    }
}

/// `.veil` with `.pop`: the window goes dim, and the panel that is open stands in its upper part. Escape and a click
/// beside the panel close it.
private struct PanelHost: View {
    let actions: TaskActionsModel

    private static let width: CGFloat = 620
    private static let margin: CGFloat = 16

    var body: some View {
        if let overlay = actions.overlay {
            GeometryReader { window in
                let top = window.size.height * 0.15
                ZStack(alignment: .top) {
                    ColorRole.overlay.color
                        .contentShape(Rectangle())
                        .onTapGesture { actions.closeOverlay() }
                        .accessibilityHidden(true)
                    panel(overlay, mostHeight: window.size.height - top - Self.margin)
                        .padding(1)  // The edge is a part of the box.
                        .frame(maxWidth: Self.width)
                        .popSurface()
                        .padding(.horizontal, Self.margin)
                        .padding(.top, top)
                        .onExitCommand { actions.perform(.clearSelection) }
                        .accessibilityElement(children: .contain)
                        .accessibilityAddTraits(.isModal)
                }
            }
            .ignoresSafeArea()
        }
    }

    @ViewBuilder
    private func panel(_ overlay: TaskActionsModel.Overlay, mostHeight: CGFloat) -> some View {
        switch overlay {
        case .palette: CommandPaletteView(palette: actions.palette, mostHeight: mostHeight)
        case .quickEntry: QuickEntryView(entry: actions.quickEntry)
        case .newProject: if let project = actions.newProject { NewProjectView(project: project) }
        case .shortcuts: ShortcutListView(mostHeight: mostHeight)
        }
    }
}
