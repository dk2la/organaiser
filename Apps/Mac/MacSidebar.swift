import OrganaiserCore
import OrganaiserDesign
import SwiftUI

/// The sidebar: the red Capture button, the other Areas, then the views of the Tracker and the Projects, which are
/// last because their number grows.
struct MacSidebar: View {
    let navigator: AppNavigator
    let tracker: TrackerModel
    let startCapture: () -> Void
    @State private var hotkey = CaptureHotkeyHint()

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 1) {
                ForEach(Area.allCases.filter { $0 != .tracker }) { area in
                    SidebarButton(
                        content: .area(area), isSelected: navigator.selectedArea == area
                    ) {
                        navigator.showStart(of: area)
                    }
                }
                header("Tracker") { UnpinnedViewsMenu(navigator: navigator, tracker: tracker) }
                view(.today)
                view(.allTasks)
                view(.withoutProject)
                PinnedViews(navigator: navigator, tracker: tracker)
                header("Projects") {
                    Button("New Project", systemImage: "plus") { showProjects(.projects) }
                        .labelStyle(.iconOnly)
                        .buttonStyle(.borderless)
                        .help("Create or edit Projects")
                }
                ForEach(tracker.projects) { project in
                    view(.project(project.id))
                        .contextMenu {
                            Button("Project Settings…") { showProjects(.projectSettings(project.id)) }
                        }
                }
            }
            .padding(.horizontal, Spacing.mediumPlus)
            .padding(.bottom, Spacing.large)
        }
        .safeAreaInset(edge: .top, spacing: 0) {
            CaptureButton(placement: .sidebar(hint: hotkey.text), action: startCapture)
                .padding(.horizontal, Spacing.mediumPlus)
                .padding(.bottom, Spacing.medium)
        }
    }

    private func view(_ view: TrackerViewID) -> some View {
        SidebarButton(
            content: .view(view, projects: tracker.projects, todayCount: tracker.todayCount),
            isSelected: navigator.selectedArea == .tracker && tracker.view == view
        ) {
            tracker.open(view)
            navigator.show(.tracker)
        }
    }

    private func showProjects(_ route: AppRoute) {
        navigator.showStart(of: .tracker)
        navigator.open(route)
    }

    private func header(_ title: String, @ViewBuilder trailing: () -> some View = { EmptyView() }) -> some View {
        HStack {
            Text(title)
                .font(TextRole.subheadline.font.weight(.semibold))
                .foregroundStyle(ColorRole.trackerTextSecondary.color)
                .accessibilityAddTraits(.isHeader)
            Spacer()
            trailing()
        }
        .padding(.horizontal, Spacing.medium)
        .padding(.top, Spacing.xLarge)
        .padding(.bottom, Spacing.xSmall)
    }
}

/// One entry of the sidebar, shown like the rows of the Tracker.
private struct SidebarButton: View {
    let content: TrackerSidebarContent
    let isSelected: Bool
    let action: () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            TrackerSidebarRow(content, state: isSelected ? .selected : isHovered ? .hovered : [])
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
    }
}
