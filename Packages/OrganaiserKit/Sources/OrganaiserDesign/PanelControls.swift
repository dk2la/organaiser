import SwiftUI

/// Type of the panels over the window (`.pop` of the redesign prototype) that lies between the text styles.
public enum PanelFont {
    /// `.pop > input`
    public static let field = FontSpec(textStyle: .title3, macSize: 16).font
    /// `.pop h3`
    public static let title = FontSpec(textStyle: .headline, weight: .bold, macSize: 15).font
    /// `.res h4`
    public static let group = FontSpec(textStyle: .subheadline, weight: .medium).font
    /// `.two .big`
    public static let name = FontSpec(textStyle: .title2, weight: .semibold).font
    /// `.saved strong` and `.saved p` of the panel over other apps
    /// (`prototype/organaiser-panel.prototype.html`), and `.card .saved strong` in the corner.
    public static let note = FontSpec(textStyle: .title3, weight: .semibold, macSize: 16).font
    public static let summary = FontSpec(textStyle: .callout, macSize: 13.5).font
    public static let cardTitle = FontSpec(textStyle: .body, weight: .medium).font
}

public extension EnvironmentValues {
    /// Whether the keys that are shown would reach this window: a panel over other apps stays open without them.
    @Entry var hasKeyboard = true
}

public extension Text {
    /// Lines as high as in a browser, which puts half of what it adds above the text and half below.
    /// - Parameter extra: how much higher they are than the font makes them.
    func lineHeight(adding extra: CGFloat) -> some View {
        lineSpacing(extra).padding(.vertical, extra / 2)
    }

    /// What an empty field of a panel says, in the color browsers give it.
    static func panelPrompt(_ text: String) -> Text {
        Text(text).foregroundStyle(PanelColor.prompt)
    }
}

enum PanelColor {
    static let prompt = Color(.sRGB, white: 117 / 255)
}

/// `.foot`: the line of small print and buttons a panel ends with.
public struct PanelFooter<Content: View>: View {
    private let content: Content

    public init(@ViewBuilder content: () -> Content) { self.content = content() }

    public var body: some View {
        HStack(spacing: Spacing.medium) { content }
            .font(ControlFont.small)
            .foregroundStyle(ColorRole.textSecondary.color)
            .padding(.horizontal, Spacing.large)
            .padding(.vertical, 9)
            .padding(.top, 1)
            .edgeLine(.top)
    }
}

/// `.wave`: five bars that move while the app listens. With Reduce Motion they stand still.
public struct ListeningWave: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    public init() {}

    public var body: some View {
        TimelineView(.animation(paused: reduceMotion)) { context in
            HStack(spacing: 3) {
                ForEach(0..<Self.barCount, id: \.self) { bar in
                    RoundedRectangle(cornerRadius: 2)
                        .frame(width: 3)
                        .scaleEffect(y: reduceMotion ? 0.6 : Self.height(of: bar, at: context.date))
                }
            }
        }
        .foregroundStyle(ColorRole.capture.color)
        .frame(height: 18)
        .accessibilityHidden(true)
    }

    private static let barCount = 5

    /// `animation: w .8s infinite alternate ease-in-out`, each bar .23 seconds ahead of the one before it.
    static func height(of bar: Int, at date: Date) -> CGFloat {
        let time = (date.timeIntervalSinceReferenceDate + Double(bar) * 0.23) / 0.8
        let part = time.truncatingRemainder(dividingBy: 1)
        let isGrowing = Int(time.rounded(.down)).isMultiple(of: 2)
        return 0.2 + 0.8 * UnitCurve.easeInOut.value(at: isGrowing ? part : 1 - part)
    }
}
