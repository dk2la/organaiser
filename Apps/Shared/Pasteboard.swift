#if os(macOS)
import AppKit

extension NSPasteboard {
    /// Replaces what is on the clipboard with `text`.
    func setCopied(_ text: String) {
        clearContents()
        setString(text, forType: .string)
    }
}
#endif
