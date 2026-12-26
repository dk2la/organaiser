import SwiftUI

/// The parts every screen of the redesign is made of, with the measures of its prototype
/// (`prototype/organaiser-redesign.prototype.html`; the CSS rule is named at each).

/// A symbol in the bar or a header that does something (`.icon`): 26 by 26 points, a soft square under the pointer.
public struct IconButton: View {
    private let title: String
    private let systemImage: String
    private let help: String
    private let action: () -> Void

    /// - Parameter help: what shows when the pointer rests on it, with the keys; the title if nil.
    public init(_ title: String, systemImage: String, help: String? = nil, action: @escaping () -> Void) {
        self.title = title
        self.systemImage = systemImage
        self.help = help ?? title
        self.action = action
    }

    public var body: some View {
        Button(action: action) { AppIcon(systemImage) }
            .buttonStyle(IconButtonStyle())
            .accessibilityLabel(title)
            .help(help)
    }
}

/// `.icon`. Also for a `Menu` whose label is an `AppIcon`, with `.menuStyle(.button)`.
public struct IconButtonStyle: ButtonStyle {
    public init() {}

    public func makeBody(configuration: Configuration) -> some View {
        HoverSurface(isPressed: configuration.isPressed) { configuration.label.frame(width: 26, height: 26) }
    }
}

/// `.chip` and `.props button`: an icon with a value, which can be changed.
public struct ChipButtonStyle: ButtonStyle {
    private let height: CGFloat

    /// - Parameter height: `touchHeight` where a finger has to hit it.
    public init(height: CGFloat = 26) { self.height = height }

    /// The least a finger needs.
    public static let touchHeight: CGFloat = 44

    public func makeBody(configuration: Configuration) -> some View {
        HoverSurface(isPressed: configuration.isPressed) {
            HStack(spacing: 6) { configuration.label }
                .font(ControlFont.small)
                .padding(.horizontal, 8)
                .frame(minHeight: height)
        }
    }
}

/// `.btn`: the main thing a panel does. `isQuiet` is `.btn.sub`, one with a frame only.
public struct AppButtonStyle: ButtonStyle {
    private let isQuiet: Bool
    private let height: CGFloat
    @Environment(\.isEnabled) private var isEnabled

    /// - Parameter height: `ChipButtonStyle.touchHeight` where a finger has to hit it.
    public init(isQuiet: Bool = false, height: CGFloat = 28) {
        self.isQuiet = isQuiet
        self.height = height
    }

    public func makeBody(configuration: Configuration) -> some View {
        let shape = RoundedRectangle(cornerRadius: height > 28 ? 9 : 6)
        configuration.label
            .font(ControlFont.smallMedium)
            .foregroundStyle((isQuiet ? ColorRole.textSecondary : .onAccent).color)
            .lineLimit(1)
            .padding(.horizontal, height > 28 ? 14 : 10)
            .frame(minHeight: height)
            .background { if !isQuiet { shape.fill(ColorRole.accent.color) } }
            .overlay { if isQuiet { shape.strokeBorder(ColorRole.separator.color) } }
            .contentShape(shape)
            .opacity(isEnabled ? (configuration.isPressed ? 0.8 : 1) : 0.5)
    }
}

/// `kbd`: the keys of an action.
public struct KeyCap: View {
    private let keys: String
    @Environment(\.hasKeyboard) private var hasKeyboard

    public init(_ keys: String) { self.keys = keys }

    public var body: some View {
        Text(keys)
            .font(TextRole.caption.font)
            .foregroundStyle(ColorRole.textSecondary.color)
            .lineLimit(1)
            .fixedSize()
            .padding(.horizontal, 6)
            .frame(height: 20)
            .overlay { RoundedRectangle(cornerRadius: 4).strokeBorder(ColorRole.separator.color) }
            .opacity(hasKeyboard ? 1 : 0.45)
    }
}

public extension View {
    /// The soft surface behind a row (`:hover` and `.on`), 7 points round as `.row` and `.n` are.
    func rowSurface(isOn: Bool, isHovered: Bool = false, radius: CGFloat = Radius.control) -> some View {
        background {
            if isOn || isHovered {
                RoundedRectangle(cornerRadius: radius)
                    .fill((isOn ? ColorRole.trackerHighlight : .trackerHover).color)
            }
        }
    }

    /// `.pop`, `#slash` and `#toast`: a panel over the window, with a thin edge and a soft shadow.
    func popSurface(radius: CGFloat = 12) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius)
        return background(ColorRole.sheet.color)
            .clipShape(shape)
            .overlay { shape.strokeBorder(ColorRole.separator.color) }
            .compositingGroup()
            .shadow(color: .black.opacity(0.3), radius: 30, y: 16)
            .shadow(color: .black.opacity(0.14), radius: 4, y: 2)
    }

    /// A line of one point along an edge (`border-*: 1px solid var(--line)`), inside the view.
    func edgeLine(_ edge: Edge) -> some View {
        let isHorizontal = edge == .top || edge == .bottom
        let alignment: Alignment = switch edge {
        case .top: .top
        case .bottom: .bottom
        case .leading: .leading
        case .trailing: .trailing
        }
        return overlay(alignment: alignment) {
            Rectangle()
                .fill(ColorRole.separator.color)
                .frame(width: isHorizontal ? nil : 1, height: isHorizontal ? 1 : nil)
                .allowsHitTesting(false)
        }
    }
}

/// `.panel .chip`: a value in the panel beside a screen. With `panelRow` in place of a button it is a field.
public struct PanelRowButtonStyle: ButtonStyle {
    public init() {}

    public func makeBody(configuration: Configuration) -> some View {
        HoverSurface(isPressed: configuration.isPressed) { configuration.label.panelRow() }
    }
}

extension View {
    /// The measures of a value in a panel: 30 points high, its icon 8 points from the edge.
    public func panelRow() -> some View {
        HStack(spacing: 6) { self }
            .font(TextRole.body.font)
            .padding(.horizontal, 8)
            .frame(minHeight: 30)
    }
}

/// Type of the prototype's controls that lies between the text styles: 13 points.
public enum ControlFont {
    public static let small = FontSpec(textStyle: .callout, macSize: 13).font
    public static let smallMedium = FontSpec(textStyle: .callout, weight: .medium, macSize: 13).font
}

/// Dim content that becomes ink on a soft square under the pointer.
private struct HoverSurface<Content: View>: View {
    let isPressed: Bool
    @ViewBuilder let content: Content
    @State private var isHovered = false

    var body: some View {
        content
            .foregroundStyle((isHovered || isPressed ? ColorRole.text : .textSecondary).color)
            .lineLimit(1)
            .rowSurface(isOn: isHovered || isPressed, radius: 6)
            .contentShape(Rectangle())
            .onHover { isHovered = $0 }
    }
}

public extension Text {
    /// What an empty field says, in the prototype's color for it (`--faint`).
    static func prompt(_ text: String) -> Text {
        Text(text).foregroundStyle(ColorRole.textTertiary.color)
    }
}
