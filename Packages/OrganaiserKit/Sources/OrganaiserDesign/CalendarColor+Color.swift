import OrganaiserCore
import SwiftUI

public extension Color {
    /// A calendar's color (user data, not a role) as SwiftUI draws it: the same sRGB components and
    /// opacity the calendar reports, in light and dark.
    static func calendar(_ color: CalendarColor) -> Color {
        Color(.sRGB, red: color.red, green: color.green, blue: color.blue, opacity: color.alpha)
    }
}
