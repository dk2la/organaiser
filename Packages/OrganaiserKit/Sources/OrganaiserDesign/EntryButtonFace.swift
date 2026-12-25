import SwiftUI

/// The one button at the bottom of the iPhone: it writes, and records while it is held. Red only then.
public struct EntryButtonFace: View {
    private let isRecording: Bool

    public init(isRecording: Bool = false) { self.isRecording = isRecording }

    public nonisolated static let diameter: CGFloat = 56

    public var body: some View {
        AppIcon(isRecording ? .microphone : .plus)
            .scaleEffect(1.5)
            .foregroundStyle((isRecording ? ColorRole.onCapture : .onAccent).color)
            .frame(width: Self.diameter, height: Self.diameter)
            .background {
                Circle()
                    .fill((isRecording ? ColorRole.capture : .accent).color)
                    .shadow(color: .black.opacity(0.3), radius: 9, y: 5)
            }
            .contentShape(Circle())
            // Like the tab bar, it does not grow with the largest text sizes, which would cover the content.
            .dynamicTypeSize(...DynamicTypeSize.xLarge)
    }
}
