// The rules are plain regexes, the same on macOS and on Linux (where SwiftLint has
// no SourceKit to tell code from comments), so they also flag a comment or a
// string that spells out a raw initializer. Name it some other way.
import SwiftUI

enum CommentsAndStrings {
    // Was Color(red: 1, green: 0, blue: 0) // lint-expect: no_raw_color
    /// Was .font(.system(size: 12)) // lint-expect: no_fixed_size_font
    static let note = "Color(white: 1)" // lint-expect: no_raw_color
}
