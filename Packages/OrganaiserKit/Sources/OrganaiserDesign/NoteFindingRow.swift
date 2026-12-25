import Foundation
import OrganaiserCore
import SwiftUI

/// What a row under a Note shows (redesign prototype `.found .row`): a Task or an Event that was found in it, as text,
/// or a Note or a Project that an old Capture proposed.
public struct NoteFindingContent: Hashable, Sendable {
    /// The SF Symbol of the type.
    public var systemImage: String
    public var title: String
    /// "Tomorrow 15:00" for an Event, "Task · Tomorrow" for a Task, and "Added" for any that is.
    public var detail: String
    public var isAdded: Bool

    /// - Parameter noteProjectKey: the Project of the Note. A Task says its Project only when that is another one.
    public init(_ row: NoteFindingsModel.Row, noteProjectKey: String?, days: RelativeDays) {
        systemImage = row.type.style.symbol
        title = row.title
        isAdded = row.isAdded
        detail = row.isAdded ? "Added" : Self.detail(of: row.command, noteProjectKey: noteProjectKey, days: days)
    }

    private static func detail(
        of command: ProposedCommand?, noteProjectKey: String?, days: RelativeDays
    ) -> String {
        func project(_ key: String?) -> String? { key == noteProjectKey ? nil : key ?? "No Project" }
        let parts: [String?] = switch command {
        case .createEvent(let event): [time(of: event, days: days)]
        case .createTask(let task):
            [
                ProposalType.task.style.label, project(task.projectKey), task.plannedDate.map(days.short),
                task.deadline.map { "due \(days.short($0))" }
            ]
        case .createNote(let note): [ProposalType.note.style.label, project(note.projectKey)]
        case .createProject(let project):
            [
                ProposalType.project.style.label, project.key,
                project.starterTasks.map { $0.count == 1 ? "1 Task" : "\($0.count) Tasks" }
            ]
        case nil: []
        }
        return parts.compactMap(\.self).joined(separator: " · ")
    }

    private static func time(of event: CreateEvent, days: RelativeDays) -> String {
        let first = Day(containing: event.start, in: days.timeZone)
        guard event.isAllDay else {
            let time = Date.FormatStyle(
                date: .omitted, time: .shortened, locale: days.locale, timeZone: days.timeZone)
            return "\(days.short(first)) \(event.start.formatted(time))"
        }
        let last = Day(containing: event.end, in: days.timeZone).adding(days: -1)
        return last > first ? "\(days.short(first)) – \(days.short(last))" : days.short(first)
    }
}

/// A row under a Note. The keys act on the highlighted one; `tools` show while the pointer is on it.
public struct NoteFindingRow<Tools: View>: View {
    private let content: NoteFindingContent
    private let isHighlighted: Bool
    private let tools: Tools
    @State private var isHovered = false

    public init(_ content: NoteFindingContent, isHighlighted: Bool, @ViewBuilder tools: () -> Tools) {
        self.content = content
        self.isHighlighted = isHighlighted
        self.tools = tools()
    }

    public var body: some View {
        HStack(spacing: 10) {
            AppIcon(content.systemImage)
            Text(content.title)
                .font(TextRole.body.font)
                .foregroundStyle((content.isAdded ? ColorRole.textSecondary : .text).color)
                .frame(maxWidth: .infinity, alignment: .leading)
            #if os(macOS)
            if isHovered { HStack(spacing: 0) { tools } }
            #endif
            Text(content.detail)
                .font(TextRole.callout.font)
                .fixedSize()
            #if os(macOS)
            if !content.isAdded { KeyCap("↩") }
            #else
            if !content.isAdded { AppIcon(.plus) }
            #endif
        }
        .foregroundStyle(ColorRole.textSecondary.color)
        .lineLimit(1)
        .padding(.horizontal, Self.horizontalPadding)
        .frame(minHeight: Self.minimumHeight)
        .rowSurface(isOn: isHighlighted, isHovered: isHovered)
        .contentShape(Rectangle())
        .onHover { isHovered = $0 }
    }

    #if os(macOS)
    private static var minimumHeight: CGFloat { 36 }
    private static var horizontalPadding: CGFloat { 10 }
    #else
    private static var minimumHeight: CGFloat { 44 }
    private static var horizontalPadding: CGFloat { 0 }
    #endif
}
