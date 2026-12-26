import Foundation
import Observation

/// The graph and the numbers of one sprint while its view is open, without any UI: shared by Mac and iPhone.
///
/// They are worked out when the sprint is opened. Afterwards they follow changes of the data at most once per `pause`,
/// not with every change of the list below them.
@MainActor
@Observable
public final class SprintReportModel {
    public let commands: CommandLayer
    public let projectID: Project.ID
    public let number: Int

    /// nil until it is loaded, and when there is no such sprint any more.
    public private(set) var report: SprintReport?
    /// Every sprint of the Project, by number.
    public private(set) var sprints: [Sprint] = []

    @ObservationIgnored private let pause: Duration

    public init(commands: CommandLayer, projectID: Project.ID, number: Int, pause: Duration = .seconds(1)) {
        self.commands = commands
        self.projectID = projectID
        self.number = number
        self.pause = pause
    }

    /// The sprints right before and after this one; nil where there is none.
    public var previous: Sprint? { sprints.last { $0.number < number } }
    public var next: Sprint? { sprints.first { $0.number > number } }

    /// Loads everything. An error needs no message of its own: the list below shows the same one.
    public func refresh() async {
        guard let projects = try? await commands.execute(ListProjects(), as: .user),
              let key = projects.first(where: { $0.id == projectID })?.key,
              let sprints = try? await commands.execute(ListSprints(projectKey: key), as: .user).sprints,
              let report = try? await commands.execute(
                GetSprint(projectKey: key, sprint: String(number)), as: .user) else {
            report = nil
            return
        }
        if self.sprints != sprints.map(\.sprint) { self.sprints = sprints.map(\.sprint) }
        if self.report != report { self.report = report }
    }

    /// Loads everything, and again after changes, also by sync, until the calling task is cancelled.
    public func follow() async {
        let updates = await commands.updates(ignoring: .besideTasks)
        await refresh()
        for await _ in updates {
            // Changes that come meanwhile are told once more at the end.
            try? await _Concurrency.Task.sleep(for: pause)
            guard !_Concurrency.Task.isCancelled else { return }
            await refresh()
        }
    }
}
