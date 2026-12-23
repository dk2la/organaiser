import OrganaiserCore
import OrganaiserDesign
import SwiftUI

/// The pull requests on GitHub that name the open Task; leave it out without any. For the Mac and the iPhone.
struct TaskPagePullRequests: View {
    let links: [GitHubLink]
    /// Removes the link for good.
    let remove: (GitHubLink) async -> Void

    /// Commits are linked only where that is switched on.
    private var heading: String {
        model.pullRequests.contains { $0.kind.known == .commit } ? "Pull requests and commits" : "Pull requests"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(heading)
                .font(TrackerMetrics.current.headerFont.font)
                .foregroundStyle(ColorRole.text.color)
                .accessibilityAddTraits(.isHeader)
                .padding(.bottom, Spacing.small)
            ForEach(links) { link in
                PullRequestRow(link: link) {
                    _Concurrency.Task { await remove(link) }
                }
            }
        }
    }
}

/// One pull request: opens it on GitHub; its link can be removed from the menu.
private struct PullRequestRow: View {
    let link: GitHubLink
    let remove: () -> Void
    @Environment(\.openURL) private var openURL
    @State private var isHovered = false
    private let metrics = TrackerMetrics.current

    private var mark: PullRequestMark { PullRequestMark(link) }
    private var isOver: Bool { link.state.known?.isOpen == false }

    var body: some View {
        HStack(spacing: Spacing.small) {
            Button(action: open) {
                HStack(alignment: .firstTextBaseline, spacing: metrics.iconSpacing) {
                    TaskPropertyIconView(.symbol(mark.symbol), color: mark.color)
                    VStack(alignment: .leading, spacing: Spacing.tiny) {
                        Text(link.title)
                            .font(metrics.titleFont.font)
                            .foregroundStyle((isOver ? ColorRole.trackerTextSecondary : .text).color)
                            .lineLimit(2)
                            .multilineTextAlignment(.leading)
                        Text(details)
                            .font(metrics.keyFont.font)
                            .foregroundStyle(ColorRole.trackerTextSecondary.color)
                            .lineLimit(2)
                            .multilineTextAlignment(.leading)
                    }
                    Spacer(minLength: 0)
                }
                .padding(.vertical, Spacing.small)
            }
            .buttonStyle(TrackerButtonStyle())
            .help(link.address.absoluteString)
            .accessibilityElement(children: .ignore)
            .accessibilityAddTraits(.isLink)
            .accessibilityLabel("\(isCommit ? "Commit" : "Pull request"): \(link.title), \(details)")
            .accessibilityAction(named: "Remove Link", remove)
            moreMenu
        }
        // The icon lines up with the heading.
        .padding(.leading, -Spacing.medium)
        .onHover { isHovered = $0 }
        .contextMenu { actions }
    }

    /// E.g. "Review requested · acme/organaiser #41 · into develop".
    private var details: String {
        let place = [link.repository, link.number.map { "#\($0)" } ?? shortHash]
            .compactMap(\.self).joined(separator: " ")
        return [
            mark.name, place, link.targetBranch.map { "into \($0)" },
            link.isByCollaborator ? nil : "from outside the repository"
        ].compactMap(\.self).joined(separator: " · ")
    }

    private var isCommit: Bool { link.kind.known == .commit }
    private var shortHash: String? { isCommit ? String(link.itemID.prefix(7)) : nil }

    private var moreMenu: some View {
        Menu("Actions", systemImage: "ellipsis") { actions }
            .labelStyle(.iconOnly)
            .menuIndicator(.hidden)
            .fixedSize()
            #if os(macOS)
            .menuStyle(.borderlessButton)
            .opacity(isHovered ? 1 : 0)
            #else
            .frame(minWidth: metrics.minimumTarget, minHeight: metrics.minimumTarget)
            .foregroundStyle(ColorRole.trackerTextSecondary.color)
            #endif
    }

    @ViewBuilder private var actions: some View {
        Button("Open on GitHub", systemImage: "arrow.up.forward.square", action: open)
        ShareLink("Share…", item: link.address)
        Divider()
        Button("Remove Link", systemImage: "xmark", role: .destructive, action: remove)
    }

    private func open() {
        // Whatever a record says, a click leads to a web page only.
        guard link.address.scheme == "https" else { return }
        openURL(link.address)
    }
}
