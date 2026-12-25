import SwiftUI

/// The few names that AppKit and UIKit give to the same thing. Everything else of the editor's layout and drawing is
/// the same code on the Mac and the iPhone.
#if canImport(AppKit)
import AppKit

typealias PlatformFont = NSFont
typealias PlatformColor = NSColor
typealias PlatformBezierPath = NSBezierPath
typealias TextStorageEditActions = NSTextStorageEditActions

extension NSBezierPath {
    convenience init(rounded rect: CGRect, radius: CGFloat) {
        self.init(roundedRect: rect, xRadius: radius, yRadius: radius)
    }
}
#else
import UIKit

typealias PlatformFont = UIFont
typealias PlatformColor = UIColor
typealias PlatformBezierPath = UIBezierPath
typealias TextStorageEditActions = NSTextStorage.EditActions

extension UIBezierPath {
    convenience init(rounded rect: CGRect, radius: CGFloat) { self.init(roundedRect: rect, cornerRadius: radius) }
}

extension CGRect {
    /// In the color that is set, as AppKit has it.
    func fill() { UIRectFillUsingBlendMode(self, .normal) }
}
#endif
