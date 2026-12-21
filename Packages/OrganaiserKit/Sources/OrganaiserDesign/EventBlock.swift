import OrganaiserCore
import SwiftUI

/// The shared Event block of the Calendar (prototype `.blk`): the title in bold, an optional time line,
/// a soft fill and a 3 pt edge in the calendar's color. The Mac week grid and the iPhone day view use it.
public struct EventBlock: View {
    let title: String
    let detail: String?
    let isRecurring: Bool
    let colors: EventColors

    /// - Parameters:
    ///   - detail: the time line, such as "9:00–10:00"; nil for a one-line block.
    ///   - surface: the background the block sits on, so the fill matches the prototype's mix.
    public init(
        title: String,
        detail: String? = nil,
        isRecurring: Bool = false,
        calendarColor: CalendarColor,
        surface: ColorRole = .background
    ) {
        self.title = title
        self.detail = detail
        self.isRecurring = isRecurring
        colors = EventColors(calendarColor: calendarColor, surface: surface)
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: Spacing.tiny) {
                Text(title).fontWeight(.semibold)
                if isRecurring {
                    Image(systemName: "repeat")
                        .accessibilityLabel("Recurring")
                }
            }
            .foregroundStyle(colors.text.color)
            .lineLimit(2)
            if let detail {
                Text(detail)
                    .foregroundStyle(colors.detailText.color)
                    .lineLimit(1)
            }
        }
        .font(Self.font)
        .padding(.vertical, Self.verticalPadding)
        .padding(.horizontal, Self.horizontalPadding)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(colors.fill.color)
        .overlay(alignment: .leading) {
            Rectangle().fill(colors.edge.color).frame(width: CalendarLayout.eventEdgeWidth)
        }
        .clipShape(RoundedRectangle(cornerRadius: Self.radius))
        .contentShape(RoundedRectangle(cornerRadius: Self.radius))
    }

    #if os(macOS)
    private static let font = TextRole.subheadline.font
    private static let radius = Radius.small
    private static let verticalPadding: CGFloat = 3
    private static let horizontalPadding: CGFloat = Spacing.small + 3
    #else
    private static let font = TextRole.footnote.font
    private static let radius: CGFloat = 6
    private static let verticalPadding = Spacing.xSmall
    private static let horizontalPadding = Spacing.medium + 3
    #endif
}

/// A calendar's round color dot (prototype `.dot`), in the legend, month rows and calendar pickers.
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

/// The calendar legend (prototype `.legend`): each calendar's dot and title.
public struct CalendarLegend: View {
    let calendars: [CalendarInfo]

    public init(calendars: [CalendarInfo]) {
        self.calendars = calendars.sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
    }

    public var body: some View {
        HStack(spacing: Spacing.mediumPlus) {
            ForEach(calendars) { calendar in
                HStack(spacing: Spacing.xSmall) {
                    CalendarDot(calendar.color)
                    Text(calendar.title).lineLimit(1)
                }
            }
        }
        .font(TextRole.subheadline.font)
        .foregroundStyle(ColorRole.textLabel.color)
    }
}

/// The red current-time line (prototype `.nowline`); on the iPhone it starts with a dot.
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
    }
}
