import Foundation
import Observation

/// The sprints of a Project in its settings, without any UI. Changes go through the model of the settings screen, which
/// also shows their errors.
@MainActor
@Observable
public final class ProjectSprintsModel {
    @ObservationIgnored private let project: ProjectSettingsModel
    private var sprints: ProjectSprints?

    public init(_ project: ProjectSettingsModel) {
        self.project = project
    }

    /// nil while the Project does not use sprints, or until it is loaded.
    public var settings: SprintSettings? { sprints?.settings.flatMap { $0.isOn ? $0 : nil } }

    /// Whether it is known if the Project uses sprints.
    public var isLoaded: Bool { sprints != nil }

    /// nil in a cooldown and before the first one starts.
    public var current: Sprint? { first(.current) }
    public var next: Sprint? { first(.upcoming) }

    private func first(_ phase: SprintPhase) -> Sprint? {
        settings == nil ? nil : sprints?.sprints.lazy.map(\.sprint).first { $0.phase == phase }
    }

    public func refresh() async {
        guard let key = project.project?.key else { return }
        do {
            let new = try await project.commands.execute(ListSprints(projectKey: key), as: .user)
            if new != sprints { sprints = new }
        } catch {
            project.errorMessage = error.localizedDescription
        }
    }

    /// Refreshes whenever the Tracker data changes, also by sync, until the calling task is cancelled.
    public func follow() async {
        let updates = await project.commands.updates()
        await refresh()  // Whatever changed before the subscription.
        for await _ in updates { await refresh() }
    }

    /// Changes one or more settings, or switches sprints on or off.
    public func change(_ set: (inout SetUpSprints) -> Void) async {
        guard let key = project.project?.key else { return }
        var command = SetUpSprints(projectKey: key)
        set(&command)
        await project.run(command)
        await refresh()
    }

    /// Whether the days of the sprints begin at another time than in `zone`, because the user has moved.
    public func followsOtherTime(than zone: TimeZone) -> Bool {
        settings.map { $0.timeZone != zone.identifier } ?? false
    }

    /// Lets the sprints that have not started follow the time zone the user is in now.
    public func useTimeZoneOfUser() async {
        guard let weeks = settings?.weeks else { return }
        await change { $0.weeks = weeks }  // Giving the rhythm again takes the time zone over.
    }
}
