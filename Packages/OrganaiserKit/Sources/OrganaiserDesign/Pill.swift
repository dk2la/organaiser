import SwiftUI

/// A small capsule label (prototype `.pill`): a Deadline, Planned date, Status, Project, Actor and so on.
public struct Pill: View {
    private let content: PillContent

    public init(_ content: PillContent) {
        self.content = content
    }

    public init(_ text: String, style: PillStyle, systemImage: String? = nil) {
        self.init(PillContent(text: text, style: style, systemImage: systemImage))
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
            if let systemImage = content.systemImage {
                Image(systemName: systemImage).imageScale(.small)
            }
            Text(content.text)
        }
        .font(Self.font)
        .lineLimit(1)
        .foregroundStyle(content.style.text.color)
        .padding(.horizontal, Spacing.small + 1)
        .padding(.vertical, 1)
        .background(content.style.background.color, in: Capsule())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(content.accessibilityLabel ?? content.text)
    }
}
