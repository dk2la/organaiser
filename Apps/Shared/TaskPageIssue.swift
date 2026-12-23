import OrganaiserCore
import OrganaiserDesign
import SwiftUI

/// The issue on GitHub that the open Task follows; leave it out without one. For the Mac and the iPhone.
struct TaskPageIssue: View {
    let issue: GitHubIssueLink
    @Environment(\.openURL) private var openURL
    private let metrics = TrackerMetrics.current

    private var mark: IssueMark { IssueMark(issue.state.known) }
    /// E.g. "Open · acme/organaiser #12".
    private var details: String { "\(mark.name) · \(issue.repository) #\(issue.number)" }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("GitHub issue")
                .font(metrics.headerFont.font)
                .foregroundStyle(ColorRole.text.color)
                .accessibilityAddTraits(.isHeader)
                .padding(.bottom, Spacing.small)
            Button(action: open) { row }
                .buttonStyle(TrackerButtonStyle())
                .help("This Task follows \(issue.address.absoluteString)")
                .accessibilityElement(children: .ignore)
                .accessibilityAddTraits(.isLink)
                .accessibilityLabel("GitHub issue: \(issue.title), \(details)")
                .contextMenu {
                    Button("Open on GitHub", systemImage: "arrow.up.forward.square", action: open)
                    ShareLink("Share…", item: issue.address)
                }
                // The icon lines up with the heading.
                .padding(.leading, -Spacing.medium)
        }
    }

    private var row: some View {
        HStack(alignment: .firstTextBaseline, spacing: metrics.iconSpacing) {
            TaskPropertyIconView(.symbol(mark.symbol), color: mark.color)
            VStack(alignment: .leading, spacing: Spacing.tiny) {
                Text(issue.title)
                    .font(metrics.titleFont.font)
                    .foregroundStyle((issue.state.known == .open ? ColorRole.text : .trackerTextSecondary).color)
                    .lineLimit(2)
                Text(details)
                    .font(metrics.keyFont.font)
                    .foregroundStyle(ColorRole.trackerTextSecondary.color)
                    .lineLimit(2)
            }
            .multilineTextAlignment(.leading)
            Spacer(minLength: 0)
        }
        .padding(.vertical, Spacing.small)
    }

    private func open() {
        // Whatever a record says, a click leads to a web page only.
        guard issue.address.scheme == "https" else { return }
        openURL(issue.address)
    }
}
