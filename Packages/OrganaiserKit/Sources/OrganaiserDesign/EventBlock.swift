import OrganaiserCore
import SwiftUI

/// The shared Event block of the Calendar (prototype `.ev`): the title, a line with the time, a soft fill and a 3 pt
/// edge in the calendar's color. The Mac week grid and the iPhone day view use it, also for the block of a new Event,
/// whose title is a field.
public struct EventBlock<Title: View>: View {
    let title: Title
    let detail: String?
    let isRecurring: Bool
    let isHighlighted: Bool
    let colors: EventColors

    /// - Parameters:
    ///   - detail: the line under the title, such as "9:00"; nil for a block of one line.
    ///   - isHighlighted: whether the panel is about the Event, or the keys are.
    ///   - surface: the background the block sits on, so the fill matches the prototype's mix.
    public init(
        detail: String? = nil, isRecurring: Bool = false, isHighlighted: Bool = false, calendarColor: CalendarColor,
        surface: ColorRole = .background, @ViewBuilder title: () -> Title
    ) {
        self.title = title()
        self.detail = detail
        self.isRecurring = isRecurring
        self.isHighlighted = isHighlighted
        colors = EventColors(calendarColor: calendarColor, surface: surface)
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            title
                .font(EventBlockMetrics.titleFont)
                .foregroundStyle(colors.text.color)
                .lineSpacing(EventBlockMetrics.lineGap)
                .padding(.vertical, EventBlockMetrics.lineGap / 2)
            if detail != nil || isRecurring {
                HStack(spacing: Spacing.xSmall) {
                    if let detail { Text(detail) }
                    if isRecurring { Image(systemName: "repeat").accessibilityLabel("Recurring") }
                }
                .font(EventBlockMetrics.detailFont)
                .foregroundStyle(colors.detailText.color)
                .lineLimit(1)
            }
        }
        // A title takes the lines it needs; the block cuts what it has no room for.
        .fixedSize(horizontal: false, vertical: true)
        .padding(.vertical, EventBlockMetrics.verticalPadding)
        .padding(.leading, CalendarLayout.eventEdgeWidth + EventBlockMetrics.horizontalPadding)
        .padding(.trailing, EventBlockMetrics.horizontalPadding)
        .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity, alignment: .topLeading)
        .background(colors.fill.color)
        .clipShape(shape)
        .overlay { EventEdge(radius: EventBlockMetrics.radius).fill(colors.edge.color) }
        .overlay {
            if isHighlighted {
                RoundedRectangle(cornerRadius: EventBlockMetrics.radius + EventBlockMetrics.outline)
                    .strokeBorder(colors.edge.color, lineWidth: EventBlockMetrics.outline)
                    .padding(-EventBlockMetrics.outline)
            }
        }
        .contentShape(shape)
    }

    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: EventBlockMetrics.radius) }
}

extension EventBlock where Title == Text {
    public init(
        title: String, detail: String? = nil, isRecurring: Bool = false, isHighlighted: Bool = false,
        calendarColor: CalendarColor, surface: ColorRole = .background
    ) {
        self.init(
            detail: detail, isRecurring: isRecurring, isHighlighted: isHighlighted, calendarColor: calendarColor,
            surface: surface
        ) { Text(title) }
    }
}

private enum EventBlockMetrics {
    static let outline: CGFloat = 1.5
    #if os(macOS)
    static let titleFont = TextRole.callout.font
    /// `<small>` in a block of 12.5 points.
    static let detailFont = FontSpec(textStyle: .caption2, macSize: 10.4).font
    static let radius = Radius.small
    static let verticalPadding: CGFloat = 3
    static let horizontalPadding: CGFloat = 7
    /// A line is 1.3 of the font size high, a little more than the system's.
    static let lineGap: CGFloat = 1.25
    #else
    static let titleFont = TextRole.footnote.font.weight(.semibold)
    static let detailFont = TextRole.footnote.font
    static let radius: CGFloat = 6
    static let verticalPadding = Spacing.xSmall
    static let horizontalPadding = Spacing.medium
    static let lineGap: CGFloat = 0
    #endif
}

/// The edge as CSS draws a left border on round corners: it follows the outer corners and runs out along the inner ones.
private struct EventEdge: Shape {
    let radius: CGFloat

    func path(in rect: CGRect) -> Path {
        let width = CalendarLayout.eventEdgeWidth
        let radius = min(radius, rect.height / 2)
        let pull = 0.5523  // Of a quarter of a circle drawn as a curve.
        let (outer, inner) = (radius * (1 - pull), radius - (radius - width) * pull)
        var path = Path()
        path.move(to: CGPoint(x: radius, y: 0))
        path.addCurve(
            to: CGPoint(x: 0, y: radius), control1: CGPoint(x: outer, y: 0), control2: CGPoint(x: 0, y: outer))
        path.addLine(to: CGPoint(x: 0, y: rect.height - radius))
        path.addCurve(
            to: CGPoint(x: radius, y: rect.height), control1: CGPoint(x: 0, y: rect.height - outer),
            control2: CGPoint(x: outer, y: rect.height))
        path.addCurve(
            to: CGPoint(x: width, y: rect.height - radius), control1: CGPoint(x: inner, y: rect.height),
            control2: CGPoint(x: width, y: rect.height - outer))
        path.addLine(to: CGPoint(x: width, y: radius))
        path.addCurve(
            to: CGPoint(x: radius, y: 0), control1: CGPoint(x: width, y: outer), control2: CGPoint(x: inner, y: 0))
        return path.offsetBy(dx: rect.minX, dy: rect.minY)
    }
}

/// A calendar's round color dot, in month rows and in the panel of an Event.
public struct CalendarDot: View {
    let color: CalendarColor
    let diameter: CGFloat

    public init(_ color: CalendarColor, diameter: CGFloat = 8) {
        self.color = color
        self.diameter = diameter
    }

    public var body: some View {
        Circle()
            .fill(Color.calendar(color))
            .frame(width: diameter, height: diameter)
            .accessibilityHidden(true)
    }
}

/// The red current-time line (prototype `.now`); on the iPhone it starts with a dot.
public struct NowLine: View {
    let showsDot: Bool

    public init(showsDot: Bool = false) {
        self.showsDot = showsDot
    }

    public var body: some View {
        Rectangle()
            .fill(ColorRole.nowLine.color)
            .frame(height: CalendarLayout.nowLineThickness)
            .overlay(alignment: .leading) {
                if showsDot {
                    Circle().fill(ColorRole.nowLine.color).frame(width: 8, height: 8).offset(x: -4)
                }
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

/// A day's number marked as today, selected or outside the month (`CalendarDayNumberStyle`).
public struct CalendarDayNumber: View {
    let text: String
    let style: CalendarDayNumberStyle
    let diameter: CGFloat
    let font: Font

    public init(_ text: String, style: CalendarDayNumberStyle, diameter: CGFloat, font: Font) {
        self.text = text
        self.style = style
        self.diameter = diameter
        self.font = font
    }

    public var body: some View {
        #if os(macOS)
        // `.dh.t b`: a round mark as wide as the number needs.
        Text(text)
            .font(font)
            .foregroundStyle(style.text.color)
            .padding(.horizontal, style.circle == nil ? 0 : 6)
            .frame(height: diameter)
            .background { if let circle = style.circle { Capsule().fill(circle.color) } }
        #else
        Text(text)
            .font(font)
            .fontWeight(style.isEmphasized ? .semibold : .regular)
            .monospacedDigit()
            .foregroundStyle(style.text.color)
            .frame(minWidth: diameter, minHeight: diameter)
            .background {
                if let circle = style.circle {
                    Circle().fill(circle.color)
                }
            }
        #endif
    }
}
