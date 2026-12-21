import SwiftUI

/// Where the red Capture button sits.
public enum CaptureButtonPlacement: Hashable, Sendable {
    /// At the top of the Mac sidebar, with the Capture hotkey as a hint (nil or empty when there is none).
    case sidebar(hint: String?)
    /// Floating above the iPhone tab bar.
    case floating
}

/// How the Capture button looks in a placement (prototype `.capbtn` and `.pcap`). Plain data.
public struct CaptureButtonStyle: Hashable, Sendable {
    public enum Shape: Hashable, Sendable {
        case rounded(cornerRadius: CGFloat)
        case capsule
    }

    public var title = "Capture"
    public var symbol = "mic.fill"
    public var fill = ColorRole.capture
    public var label = ColorRole.onCapture
    public var font: FontSpec
    public var shape: Shape
    /// The fixed height, or nil to fit the label.
    public var height: CGFloat?
    public var horizontalPadding: CGFloat
    public var verticalPadding: CGFloat
    public var hint: String?
    /// The glow under the button, if any.
    public var shadow: ColorRole?
    /// True when the button spans its container, as in the sidebar.
    public var fillsWidth: Bool

    public static func style(for placement: CaptureButtonPlacement) -> CaptureButtonStyle {
        switch placement {
        case .sidebar(let hint):
            CaptureButtonStyle(
                font: FontSpec(textStyle: .body, weight: .semibold), shape: .rounded(cornerRadius: 9), height: nil,
                horizontalPadding: Spacing.mediumPlus, verticalPadding: Spacing.medium,
                hint: hint?.isEmpty == false ? hint : nil, shadow: nil, fillsWidth: true)
        case .floating:
            CaptureButtonStyle(
                font: FontSpec(textStyle: .headline, weight: .semibold), shape: .capsule, height: floatingHeight,
                horizontalPadding: Spacing.xLarge + Spacing.xSmall, verticalPadding: 0,
                hint: nil, shadow: .captureShadow, fillsWidth: false)
        }
    }
}

public extension CaptureButtonStyle {
    /// The floating button's distance from the trailing edge and from the tab bar (prototype `.pcap`).
    static let floatingEdgeInset = Spacing.xLarge
    /// The iPhone tab bar's height, which the floating button sits above.
    static let tabBarHeight: CGFloat = 49
    /// The floating button's bottom padding over the tab view: above the tab bar by the edge inset.
    static let floatingBottomPadding = tabBarHeight + floatingEdgeInset
    /// The room a scrolling tab leaves at the end of its content, so the floating button covers none of
    /// it: the button's inset and height above the tab bar, plus air.
    static let floatingContentClearance = floatingEdgeInset + floatingHeight + Spacing.xxLarge
    /// The floating button's height (prototype `.pcap`: 50 pt).
    static let floatingHeight: CGFloat = 50
}

/// The red Capture button, the same on Mac and iPhone (ADR 0004).
public struct CaptureButton: View {
    private let style: CaptureButtonStyle
    private let action: () -> Void

    public init(placement: CaptureButtonPlacement, action: @escaping () -> Void) {
        style = CaptureButtonStyle.style(for: placement)
        self.action = action
    }

    public var body: some View {
        Button(action: action) {
            HStack(spacing: Spacing.medium) {
                Image(systemName: style.symbol)
                Text(style.title)
                if style.fillsWidth { Spacer(minLength: Spacing.medium) }
                if let hint = style.hint {
                    Text(hint)
                        .font(TextRole.caption.font)
                        .fontWeight(.regular)
                        .opacity(0.75)
                }
            }
            .font(style.font.font)
            .foregroundStyle(style.label.color)
            .padding(.horizontal, style.horizontalPadding)
            .padding(.vertical, style.verticalPadding)
            .frame(maxWidth: style.fillsWidth ? .infinity : nil)
            .frame(height: style.height)
            .background(background)
            .contentShape(contentShape)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("New Capture")
        .accessibilityHint(style.hint.map { "Hotkey \($0)" } ?? "")
    }

    @ViewBuilder private var background: some View {
        switch style.shape {
        case .rounded(let radius):
            RoundedRectangle(cornerRadius: radius, style: .continuous).fill(style.fill.color)
        case .capsule:
            Capsule()
                .fill(style.fill.color)
                .shadow(color: (style.shadow ?? .captureShadow).color, radius: 9, y: 6)
                .shadow(color: ColorRole.shadowCard.color, radius: 1.5, y: 1)
        }
    }

    private var contentShape: AnyShape {
        switch style.shape {
        case .rounded(let radius): AnyShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
        case .capsule: AnyShape(Capsule())
        }
    }
}
