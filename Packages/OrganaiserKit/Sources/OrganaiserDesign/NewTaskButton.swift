import SwiftUI

/// The round button beside the iPhone's red Capture button: as high as that one but quiet, so that the red one
/// stays the first to see.
public struct NewTaskButton: View {
    private let action: () -> Void

    public init(action: @escaping () -> Void) {
        self.action = action
    }

    public var body: some View {
        Button(action: action) {
            Image(systemName: "plus")
                .font(TextRole.headline.font)
                .foregroundStyle(ColorRole.text.color)
                .frame(width: CaptureButtonStyle.floatingHeight, height: CaptureButtonStyle.floatingHeight)
                .background {
                    Circle()
                        .fill(ColorRole.card.color)
                        .shadow(color: ColorRole.shadowCard.color, radius: 6, y: 3)
                }
                .overlay { Circle().strokeBorder(ColorRole.trackerBorder.color) }
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("New Task")
    }
}
