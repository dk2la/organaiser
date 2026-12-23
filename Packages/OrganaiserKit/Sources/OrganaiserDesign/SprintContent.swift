import Foundation
import OrganaiserCore

/// What the top of a sprint's view says and draws. Plain data, testable without rendering.
public struct SprintContent: Hashable, Sendable {
    /// "Dec 14 – Dec 27".
    public var dates: String
    /// "5 days left", "Starts tomorrow"; nil for a past sprint.
    public var time: String?
    /// nil when there is nothing to draw: an upcoming sprint, or one that never had Tasks.
    public var graph: SprintGraphContent?
    /// Only for an upcoming sprint.
    public var capacity: SprintCapacityContent?
    /// What became of the Tasks of a past sprint: "7 Tasks completed, 2 went on to Sprint 5".
    public var outcome: String?
    /// Said in place of what is missing.
    public var message: String?

    public init(_ report: SprintReport, on days: RelativeDays) {
        let sprint = report.sprint
        dates = "\(days.dayOfYear(sprint.startDay)) – \(days.dayOfYear(sprint.endDay))"
        let hadTasks = ([report.start] + report.days.map(\.numbers)).contains { $0?.scope ?? 0 > 0 }
        if hadTasks { graph = SprintGraphContent(report, on: days) }
        switch sprint.phase {
        case .past:
            outcome = report.outcome.flatMap { Self.text($0, next: sprint.number + 1) }
            if graph == nil { message = outcome == nil ? "This sprint had no Tasks." : nil }
        case .current:
            let left = report.days.count { $0.numbers == nil }
            time = left == 0 ? "Last day" : "\(left + 1) days left"
            if graph == nil { message = "No Tasks in this sprint yet." }
        case .upcoming:
            let start = days.relative(sprint.startDay)
            time = start == "Today" || start == "Tomorrow" ? "Starts \(start.lowercased())" : "Starts \(start)"
            capacity = report.capacity.map { SprintCapacityContent($0, for: report) }
            if capacity == nil {
                message = "How much fits in shows here once a sprint with "
                    + (report.isInPoints ? "estimates" : "Tasks") + " is completed."
            }
        }
    }

    private static func text(_ outcome: SprintOutcomes, next: Int) -> String? {
        func tasks(_ count: Int) -> String { count == 1 ? "1 Task" : "\(count) Tasks" }
        let parts = [
            (outcome.completed, "completed"), (outcome.rolledOver, "went on to Sprint \(next)"),
            (outcome.left, "left for Backlog"), (outcome.canceled, "canceled")
        ].filter { $0.0 > 0 }
        guard let first = parts.first else { return nil }
        return ([tasks(first.0) + " " + first.1] + parts.dropFirst().map { "\($0.0) \($0.1)" })
            .joined(separator: ", ")
    }
}

/// How much an upcoming sprint has compared with what the ones before completed.
public struct SprintCapacityContent: Hashable, Sendable {
    /// "14 of 11 points planned".
    public var text: String
    /// "127%"; nil when nothing was ever completed, so that there is nothing to compare with.
    public var percent: String?
    /// How far the bar is filled, from 0 to 1.
    public var fraction: Double
    public var isOver: Bool
    /// "3 points more than usual"; nil while it fits.
    public var warning: String?
    /// "Average of Sprints 1, 2 and 3".
    public var basis: String

    init(_ capacity: SprintCapacity, for report: SprintReport) {
        // While none of its Tasks has points, the sprint is told in Tasks and the capacity in points.
        let planned = report.isInPoints == capacity.isInPoints ? report.numbers?.scope ?? 0 : 0
        let unit = SprintGraphContent.unit(capacity.isInPoints, count: capacity.amount)
        text = "\(planned) of \(capacity.amount) \(unit) planned"
        fraction = capacity.amount > 0 ? min(1, Double(planned) / Double(capacity.amount)) : planned > 0 ? 1 : 0
        percent = capacity.amount > 0
            ? "\(Int((Double(planned) / Double(capacity.amount) * 100).rounded()))%" : nil
        isOver = planned > capacity.amount
        let excess = planned - capacity.amount
        warning = isOver
            ? "\(excess) \(SprintGraphContent.unit(capacity.isInPoints, count: excess)) more than usual" : nil
        let numbers = capacity.basis.map(\.number).sorted().map(String.init)
        basis = switch numbers.count {
        case 1: "What Sprint \(numbers[0]) completed"
        default: "Average of Sprints \(numbers.dropLast().joined(separator: ", ")) and \(numbers.last ?? "")"
        }
    }
}

/// The graph of a sprint: what it had in it, what of that was started and completed, and the target line.
///
/// Along the bottom a day is the space between two whole numbers: 0 is the start of the sprint, 1 the end of its first
/// day.
public struct SprintGraphContent: Hashable, Sendable {
    /// What the sprint had at one moment.
    public struct Point: Hashable, Sendable, Identifiable {
        public var id: Int
        public var scope: Int
        /// Completed and started together: that line lies on top of the completed one.
        public var active: Int
        public var completed: Int
    }

    public struct Label: Hashable, Sendable, Identifiable {
        /// The place of the day, from 0.
        public var id: Int
        public var text: String
    }

    public enum Line: CaseIterable, Hashable, Sendable {
        case scope, started, completed, target

        public var name: String {
            switch self {
            case .scope: "Scope"
            case .started: "Started"
            case .completed: "Completed"
            case .target: "Target"
            }
        }
    }

    /// The start, then the end of each day so far.
    public private(set) var points: [Point]
    /// The target at the start, then at the end of every day.
    public private(set) var target: [Double]
    /// The places of Saturdays and Sundays, where the target stands still.
    public private(set) var weekends: [Int]
    public private(set) var labels: [Label]
    /// The numbers at the side, from 0.
    public private(set) var scale: [Int]
    public private(set) var top: Int
    /// "Points" or "Tasks".
    public private(set) var unit: String
    /// Whether the last point is now.
    public private(set) var isRunning: Bool
    private let names: [String]
    private let locale: Locale

    public var dayCount: Int { target.count - 1 }

    init(_ report: SprintReport, on days: RelativeDays) {
        let numbers = [report.start].compactMap(\.self) + report.days.compactMap(\.numbers)
        points = numbers.enumerated().map { place, numbers in
            Point(
                id: place, scope: numbers.scope, active: numbers.completed + numbers.started,
                completed: numbers.completed)
        }
        target = [0] + report.days.map(\.target)
        weekends = report.days.indices.filter { report.days[$0].day.isWeekend }
        // Every day of a week, every second day of two; for longer sprints the first day of each week.
        let step = report.days.count <= 7 ? 1 : report.days.count <= 14 ? 2 : 7
        labels = stride(from: 0, to: report.days.count, by: step).map { place in
            let day = report.days[place].day
            let isNewMonth = place == 0 || step == 7 || day.day <= step
            return Label(id: place, text: isNewMonth ? days.dayOfYear(day) : String(day.day))
        }
        top = max(numbers.map(\.scope).max() ?? 0, 1)
        scale = Self.scale(to: top)
        unit = report.isInPoints ? "Points" : "Tasks"
        isRunning = report.sprint.phase == .current
        names = ["Start"] + report.days.map { days.date($0.day) }
        locale = days.locale
    }

    static func unit(_ isInPoints: Bool, count: Int) -> String {
        isInPoints ? count == 1 ? "point" : "points" : count == 1 ? "Task" : "Tasks"
    }

    /// At most five round numbers from 0 to `top`.
    static func scale(to top: Int) -> [Int] {
        var step = 1
        for factor in [2, 5, 10, 20, 25, 50, 100, 200, 250, 500, 1_000, 2_000, 5_000, 10_000] where top / step > 4 {
            step = factor
        }
        return Array(stride(from: 0, through: top, by: step))
    }

    // MARK: Reading a day

    /// The point read when none is pointed at: now, or the end of a sprint that is over.
    public var lastPoint: Int { points.count - 1 }

    /// The name of a moment: "Start", "Wed, Dec 16", and for the last one "Now" or "At the end".
    public func name(ofPoint place: Int?) -> String {
        guard let place, names.indices.contains(place), place != lastPoint else {
            return isRunning ? "Now" : "At the end"
        }
        return names[place]
    }

    /// The number of a line at a moment, by default the last one; nil for a day to come, which has only a target.
    public func value(of line: Line, atPoint place: Int?) -> String? {
        let place = place ?? lastPoint
        if line == .target {
            return target.indices.contains(place)
                ? target[place].formatted(.number.precision(.fractionLength(0...1)).locale(locale)) : nil
        }
        guard points.indices.contains(place) else { return nil }
        let point = points[place]
        return switch line {
        case .scope: String(point.scope)
        case .started: String(point.active - point.completed)
        case .completed: String(point.completed)
        case .target: nil
        }
    }

    /// What VoiceOver reads: "Now: Scope 8, Started 2, Completed 3, Target 4 Tasks".
    public func sentence(atPoint place: Int?) -> String {
        let values = Line.allCases.compactMap { line in value(of: line, atPoint: place).map { "\(line.name) \($0)" } }
        return "\(name(ofPoint: place)): \(values.joined(separator: ", ")) \(unit)"
    }
}

extension RelativeDays {
    /// "Dec 18", never "Today".
    func dayOfYear(_ day: Day) -> String { formatted(day) { $0.month(.abbreviated).day() } }
}
