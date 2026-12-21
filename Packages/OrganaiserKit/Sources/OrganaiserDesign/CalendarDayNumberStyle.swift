/// How a day's number is marked in the Calendar: the Mac week header and month grid, the iPhone week
/// strip and month grid. Prototype: `.today` (red circle on the Mac, red text on the iPhone), `.sel`
/// (iPhone: filled with the text color, red when it is today), `.out` (days outside the month, dimmed).
public struct CalendarDayNumberStyle: Hashable, Sendable {
    /// The number's color.
    public var text: ColorRole
    /// The circle behind the number, if any.
    public var circle: ColorRole?
    /// True for a heavier weight (today and the selected day).
    public var isEmphasized: Bool

    public init(text: ColorRole, circle: ColorRole?, isEmphasized: Bool) {
        self.text = text
        self.circle = circle
        self.isEmphasized = isEmphasized
    }

    /// The style of a day's number. Only the iPhone selects a day; on the Mac `isSelected` is ignored.
    public init(isToday: Bool, isSelected: Bool = false, isInMonth: Bool, platform: DesignPlatform) {
        switch platform {
        case .mac:
            if isToday {
                self.init(text: .onToday, circle: .today, isEmphasized: true)
            } else {
                self.init(text: isInMonth ? .text : .textQuaternary, circle: nil, isEmphasized: false)
            }
        case .iPhone:
            switch (isSelected, isToday) {
            case (true, true): self.init(text: .onToday, circle: .today, isEmphasized: true)
            case (true, false): self.init(text: .background, circle: .text, isEmphasized: true)
            case (false, true): self.init(text: .today, circle: nil, isEmphasized: true)
            case (false, false):
                self.init(text: isInMonth ? .text : .textQuaternary, circle: nil, isEmphasized: false)
            }
        }
    }
}
