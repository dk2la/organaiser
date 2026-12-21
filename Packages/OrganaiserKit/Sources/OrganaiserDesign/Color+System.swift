import SwiftUI
#if canImport(UIKit)
import UIKit
#endif

#if canImport(UIKit)
public extension Color {
    /// The system's main background color (UIKit `systemBackground`): white in light, black in dark.
    /// The iPhone month view draws the selected day's number in it, cut out of the accent circle.
    static let systemBackground = Color(uiColor: .systemBackground)
}
#endif
