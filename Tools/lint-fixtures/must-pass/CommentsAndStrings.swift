// Comments and strings may name the raw initializers: Color(red: 1, green: 0, blue: 0)
// and .font(.system(size: 12)). Only code is checked.
import SwiftUI

enum CommentsAndStrings {
    /// Was Color(white: 1) and .system(size: 9).
    static let note = "Color(white: 1) and .system(size: 12)"
    static let escaped = "a \"Color(white: 1)\" quote"
    static let raw = #"Color(red: 0, green: 0, blue: 0) "quoted" .system(size: 3)"#
    static let multiline = """
        Color(white: 1)
        .font(.system(size: 12))
        """
    /* Block comment: Color(white: 1) /* nested: .system(size: 1) */ still a comment Color(x) */
    static let interpolated = "\(CommentsAndStrings.note) Color(white: 0)"
}
