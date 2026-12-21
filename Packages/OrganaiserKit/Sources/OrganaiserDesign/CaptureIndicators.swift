import SwiftUI

/// The red wave while a Capture records (prototype `.wave`); it holds still with Reduce Motion on.
public struct RecordingIndicator: View {
    private let isActive: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    public init(isActive: Bool = true) {
        self.isActive = isActive
    }

    public var body: some View {
        Image(systemName: "waveform")
            .font(TextRole.title3.font)
            .foregroundStyle(ColorRole.capture.color)
            .symbolEffect(.variableColor.iterative, isActive: isActive && !reduceMotion)
            .accessibilityLabel("Recording")
    }
}

/// The spinner while a Capture becomes Proposals (prototype `.spin`, in the processing color).
public struct ProcessingIndicator: View {
    public init() {}

    public var body: some View {
        ProgressView()
            .controlSize(.small)
            .tint(ColorRole.processing.color)
    }
}
