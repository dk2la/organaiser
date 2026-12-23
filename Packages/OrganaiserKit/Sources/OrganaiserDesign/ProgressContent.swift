import OrganaiserCore
import SwiftUI

/// How much of an epic, a milestone or a parent Task is completed, as the Tracker writes and draws it. Plain data.
public struct ProgressContent: Hashable, Sendable {
    /// Between 0 and 1.
    public var fraction: Double
    /// "3/8".
    public var short: String
    /// "3 of 8 Tasks", or "5 of 13 points" where the Project uses estimates.
    public var text: String
    /// What VoiceOver reads: "3 of 8 Tasks completed".
    public var spoken: String

    public init(_ progress: TaskProgress) {
        fraction = progress.total > 0 ? min(1, Double(progress.completed) / Double(progress.total)) : 0
        short = "\(progress.completed)/\(progress.total)"
        let unit = switch (progress.isInPoints, progress.total) {
        case (true, 1): "point"
        case (true, _): "points"
        case (false, 1): "Task"
        case (false, _): "Tasks"
        }
        text = "\(progress.completed) of \(progress.total) \(unit)"
        spoken = "\(text) completed"
    }

    /// "38 %" in the user's locale. All of it only when all is completed.
    public func percent(locale: Locale = .current) -> String {
        (fraction * 100).rounded(.down).formatted(.number.precision(.fractionLength(0)).locale(locale)) + "%"
    }
}

/// Progress as a small ring, in the size of a Status icon.
public struct ProgressRing: View {
    private let content: ProgressContent
    @ScaledMetric(relativeTo: .body) private var size = TrackerMetrics.current.iconSize

    public init(_ content: ProgressContent) {
        self.content = content
    }

    public var body: some View {
        let line = size / 7
        ZStack {
            Circle().inset(by: line / 2)
                .stroke(ColorRole.trackerTextSecondary.color.opacity(0.35), lineWidth: line)
            Circle().inset(by: line / 2)
                .trim(from: 0, to: content.fraction)
                .stroke(ColorRole.trackerStatusCompleted.color, style: StrokeStyle(lineWidth: line, lineCap: .round))
                .rotationEffect(.degrees(-90))
        }
        .frame(width: size, height: size)
        .accessibilityElement()
        .accessibilityLabel(content.spoken)
    }
}

/// Progress as a thin bar over the width it gets.
public struct ProgressBar: View {
    private let content: ProgressContent

    public init(_ content: ProgressContent) {
        self.content = content
    }

    public var body: some View {
        GeometryReader { geometry in
            Capsule().fill(ColorRole.trackerHighlight.color)
                .overlay(alignment: .leading) {
                    if content.fraction > 0 {
                        Capsule().fill(ColorRole.trackerStatusCompleted.color)
                            .frame(width: max(geometry.size.height, geometry.size.width * content.fraction))
                    }
                }
        }
        .frame(height: 4)
        .accessibilityElement()
        .accessibilityLabel(content.spoken)
    }
}
