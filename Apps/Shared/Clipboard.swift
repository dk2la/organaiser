import SwiftUI

/// The system's clipboard.
@MainActor
enum Clipboard {
    /// Replaces what is on it with `text`.
    static func copy(_ text: String) {
        #if os(macOS)
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        #else
        UIPasteboard.general.string = text
        #endif
    }
}
