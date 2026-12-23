import Charts
import SwiftUI

/// The graph of a sprint with its legend. Pointing at a day, or touching it, shows the numbers of that day in the
/// legend, so nothing covers the lines.
public struct SprintGraph: View {
    private let content: SprintGraphContent
    @State private var place: Int?

    public init(_ content: SprintGraphContent) {
        self.content = content
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: Spacing.mediumPlus) {
            legend
            chart
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Graph of the sprint")
        .accessibilityValue(content.sentence(atPoint: place))
        .accessibilityAdjustableAction { direction in
            let step = direction == .increment ? 1 : -1
            place = min(max((place ?? content.lastPoint) + step, 0), content.dayCount)
        }
    }

    // MARK: Legend

    private var legend: some View {
        WrappingLayout(spacing: Spacing.xLarge) {
            Text(content.name(ofPoint: place))
                .font(TextRole.callout.font.weight(.semibold))
                .foregroundStyle(ColorRole.text.color)
            ForEach(SprintGraphContent.Line.allCases, id: \.self) { line in
                HStack(spacing: Spacing.small) {
                    LineKey(line: line)
                    Text(line.name).foregroundStyle(ColorRole.trackerTextSecondary.color)
                    Text(content.value(of: line, atPoint: place) ?? "–")
                        .monospacedDigit()
                        .fontWeight(.medium)
                        .foregroundStyle(ColorRole.text.color)
                    if line == .scope {
                        Text(content.unit).foregroundStyle(ColorRole.trackerTextSecondary.color)
                    }
                }
                .font(TextRole.callout.font)
            }
        }
    }

    // MARK: Lines

    private var chart: some View {
        Chart {
            ForEach(content.weekends, id: \.self) { day in
                RectangleMark(xStart: .value("Day", day), xEnd: .value("Day", day + 1))
                    .foregroundStyle(ColorRole.trackerHover.color)
            }
            areas
            targetLine
            line(.scope, \.scope)
            line(.started, \.active)
            line(.completed, \.completed)
            marker
        }
        .chartXScale(domain: 0...content.dayCount)
        .chartYScale(domain: 0...content.top)
        .chartXAxis {
            AxisMarks(values: content.labels.map { Double($0.id) + 0.5 }) { mark in
                AxisValueLabel(anchor: .top) {
                    Text(content.labels[mark.index].text)
                        .font(TextRole.caption.font)
                        .foregroundStyle(ColorRole.trackerTextSecondary.color)
                        .fixedSize()
                }
            }
        }
        .chartYAxis {
            AxisMarks(position: .leading, values: content.scale) { mark in
                AxisGridLine(stroke: StrokeStyle(lineWidth: 1)).foregroundStyle(ColorRole.trackerBorder.color)
                AxisValueLabel {
                    Text(content.scale[mark.index], format: .number)
                        .font(TextRole.caption.font)
                        .monospacedDigit()
                        .foregroundStyle(ColorRole.trackerTextSecondary.color)
                }
            }
        }
        .chartLegend(.hidden)
        .modifier(DayPicker(place: $place, count: content.dayCount))
        .frame(height: 132)
        // Larger labels would run into each other. The legend above grows with the text.
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
    }

    @ChartContentBuilder private var areas: some ChartContent {
        ForEach(content.points) { point in
            AreaMark(
                x: .value("Day", point.id), yStart: .value("Tasks", 0), yEnd: .value("Tasks", point.completed),
                series: .value("Line", "completed area"))
                .foregroundStyle(ColorRole.trackerStatusCompleted.color.opacity(0.14))
            AreaMark(
                x: .value("Day", point.id), yStart: .value("Tasks", point.completed),
                yEnd: .value("Tasks", point.active), series: .value("Line", "started area"))
                .foregroundStyle(ColorRole.trackerStatusStarted.color.opacity(0.14))
        }
    }

    private var targetLine: some ChartContent {
        ForEach(Array(content.target.enumerated()), id: \.offset) { place, value in
            LineMark(x: .value("Day", place), y: .value("Tasks", value), series: .value("Line", "target"))
                .lineStyle(StrokeStyle(lineWidth: 1.5, dash: [6, 4]))
                .foregroundStyle(SprintGraphContent.Line.target.color)
        }
    }

    private func line(
        _ line: SprintGraphContent.Line, _ value: KeyPath<SprintGraphContent.Point, Int>
    ) -> some ChartContent {
        ForEach(content.points) { point in
            LineMark(
                x: .value("Day", point.id), y: .value("Tasks", point[keyPath: value]),
                series: .value("Line", line.name))
                .lineStyle(StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
                .foregroundStyle(line.color)
        }
    }

    /// Where the numbers in the legend are from: the day pointed at, or now.
    @ChartContentBuilder private var marker: some ChartContent {
        if let place {
            RuleMark(x: .value("Day", place))
                .lineStyle(StrokeStyle(lineWidth: 1))
                .foregroundStyle(ColorRole.trackerTextSecondary.color)
        }
        let shown = place ?? (content.isRunning ? content.lastPoint : nil)
        if let shown, content.points.indices.contains(shown) {
            let point = content.points[shown]
            dot(point.id, point.scope, .scope)
            if point.active > point.completed { dot(point.id, point.active, .started) }
            dot(point.id, point.completed, .completed)
        }
    }

    private func dot(_ place: Int, _ value: Int, _ line: SprintGraphContent.Line) -> some ChartContent {
        PointMark(x: .value("Day", place), y: .value("Tasks", value))
            .symbol {
                Circle().fill(line.color).frame(width: 8, height: 8)
                    .padding(2)
                    .background(ColorRole.background.color, in: .circle)
            }
    }
}

extension SprintGraphContent.Line {
    /// Started and Completed have the color of their Status icons.
    var color: Color {
        switch self {
        case .scope: ColorRole.trackerStatusIdle.color
        case .started: ColorRole.trackerStatusStarted.color
        case .completed: ColorRole.trackerStatusCompleted.color
        case .target: ColorRole.trackerTextSecondary.color
        }
    }
}

/// A short piece of the line, beside its name.
private struct LineKey: View {
    let line: SprintGraphContent.Line

    var body: some View {
        Path { path in
            path.move(to: CGPoint(x: 1, y: 4))
            path.addLine(to: CGPoint(x: 15, y: 4))
        }
        .stroke(line.color, style: line == .target
            ? StrokeStyle(lineWidth: 1.5, dash: [4, 3]) : StrokeStyle(lineWidth: 2, lineCap: .round))
        .frame(width: 16, height: 8)
    }
}

/// Finds the moment closest to the pointer or the finger.
private struct DayPicker: ViewModifier {
    @Binding var place: Int?
    let count: Int

    func body(content: Content) -> some View {
        #if os(macOS)
        content.chartOverlay { chart in
            GeometryReader { geometry in
                Rectangle().fill(.clear).contentShape(.rect)
                    .onContinuousHover { phase in
                        guard case .active(let point) = phase, let frame = chart.plotFrame.map({ geometry[$0] }),
                              let day: Double = chart.value(atX: point.x - frame.minX) else {
                            place = nil
                            return
                        }
                        pick(day)
                    }
            }
        }
        #else
        content.chartXSelection(value: Binding<Double?> { nil } set: { day in
            if let day { pick(day) } else { place = nil }
        })
        #endif
    }

    private func pick(_ day: Double) {
        let nearest = min(max(Int(day.rounded()), 0), count)
        if nearest != place { place = nearest }
    }
}

/// How much of the capacity of an upcoming sprint is used.
public struct SprintCapacityView: View {
    private let content: SprintCapacityContent

    public init(_ content: SprintCapacityContent) {
        self.content = content
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: Spacing.small) {
            WrappingLayout(spacing: Spacing.large) {
                Text(content.text)
                    .fontWeight(.medium)
                    .foregroundStyle(ColorRole.text.color)
                if let percent = content.percent {
                    Text(percent).monospacedDigit().foregroundStyle(ColorRole.trackerTextSecondary.color)
                }
                if let warning = content.warning {
                    Label(warning, systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(ColorRole.trackerDateSoon.color)
                }
            }
            GeometryReader { geometry in
                Capsule().fill(ColorRole.trackerHighlight.color)
                    .overlay(alignment: .leading) {
                        if content.fraction > 0 {
                            Capsule()
                                .fill((content.isOver ? ColorRole.trackerDateSoon : .trackerStatusCompleted).color)
                                .frame(width: max(geometry.size.height, geometry.size.width * content.fraction))
                        }
                    }
            }
            .frame(height: 6)
            .frame(maxWidth: 360)
            .accessibilityHidden(true)
            Text(content.basis).foregroundStyle(ColorRole.trackerTextSecondary.color)
        }
        .font(TextRole.callout.font)
        .accessibilityElement(children: .combine)
    }
}
