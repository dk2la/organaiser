// Code right after a comment or a string is still checked.
import SwiftUI

enum CodeAfterCommentsAndStrings {
    static let label = "Color(" ; static let tint = Color(white: 1) // lint-expect: no_raw_color
    /* Color( */ static let font = Font.system(size: 12) // lint-expect: no_fixed_size_font
    static let raw = #"x"# ; static let other = Color(red: 1, green: 0, blue: 0) // lint-expect: no_raw_color
}
