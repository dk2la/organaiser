import SwiftUI

/// A small capsule label (prototype `.pill`): a Deadline, Planned date, Status, Project, Actor and so on.
public struct Pill: View {
    private let text: String
    private let style: PillStyle
    private let systemImage: String?
    private let accessibilityText: String?

    public init(_ text: String, style: PillStyle, systemImage: String? = nil) {
        self.text = text
        self.style = style
        self.systemImage = systemImage
        accessibilityText = nil
    }

    public init(_ pill: TaskPill) {
        text = pill.text
        style = pill.style
        systemImage = pill.systemImage
        accessibilityText = pill.accessibilityLabel
    }

    /// The prototype's 11 pt pill text: subheadline on the Mac, caption on the iPhone.
    private static let font: Font = {
        #if os(macOS)
        TextRole.subheadline.font
        #else
        TextRole.caption.font
        #endif
    }()

    public var body: some View {
        HStack(spacing: Spacing.tiny + 1) {
            if let systemImage {
                Image(systemName: systemImage).imageScale(.small)
            }
            Text(text)
        }
        .font(Self.font)
        .lineLimit(1)
        .foregroundStyle(style.text.color)
        .padding(.horizontal, Spacing.small + 1)
        .padding(.vertical, 1)
        .background(style.background.color, in: Capsule())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityText ?? text)
    }
}
