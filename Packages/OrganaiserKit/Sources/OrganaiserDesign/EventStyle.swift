import OrganaiserCore

/// How an Event looks in the Calendar, derived from its calendar's color (EventKit stays the source of
/// the color): a soft fill, a solid edge in the calendar color and text that stays readable on the fill.
/// Plain data for one appearance, so it can be tested without rendering.
///
/// Prototype `.ev`: `background: color-mix(in srgb, var(--c) 20%, var(--bg))`, `border-left: 3px solid var(--c)`, the
/// title in `--ink` and the time in `--dim`.
public struct EventStyle: Hashable, Sendable {
    /// The block's background: the calendar color mixed into the surface behind it (opaque).
    public var fill: ColorValue
    /// The 3 pt edge and the calendar dot: the calendar color itself.
    public var edge: ColorValue
    /// The title.
    public var text: ColorValue
    /// The time line under the title.
    public var detailText: ColorValue

    /// The share of the calendar color in the fill.
    public static let fillShare = 0.2

    /// The least contrast of the title against the fill (WCAG AA for text).
    public static let minimumTextContrast = 4.5
    /// The least contrast of the time line against the fill.
    public static let minimumDetailContrast = 3.0

    /// The style of an Event in `calendarColor`, drawn on the opaque `surface` in `appearance`.
    public init(calendarColor: CalendarColor, appearance: Appearance, surface: ColorValue) {
        let edge = ColorValue(red: calendarColor.red, green: calendarColor.green, blue: calendarColor.blue, opacity: 1)
        let text = (ColorPalette.mac[.eventText] ?? Self.fallbackText).value(in: appearance)
        let detail = (ColorPalette.mac[.textSecondary] ?? Self.fallbackText).value(in: appearance)

        // The prototype's share, lowered (towards the plain surface) only if a calendar color would
        // otherwise make the text hard to read.
        var share = Self.fillShare
        var fill = Self.mix(edge, share: share, into: surface)
        while share > 0, !Self.isReadable(text: text, detail: detail, on: fill) {
            share = max(share - 0.01, 0)
            fill = Self.mix(edge, share: share, into: surface)
        }

        self.fill = fill
        self.edge = edge
        self.text = text
        detailText = detail
    }

    private static func mix(_ color: ColorValue, share: Double, into surface: ColorValue) -> ColorValue {
        var top = color
        top.opacity = share
        var behind = surface
        behind.opacity = 1
        return top.composited(over: behind)
    }

    private static func isReadable(text: ColorValue, detail: ColorValue, on fill: ColorValue) -> Bool {
        text.contrastRatio(with: fill) >= minimumTextContrast
            && detail.composited(over: fill).contrastRatio(with: fill) >= minimumDetailContrast
    }

    private static let fallbackText = AppearanceColors(
        light: ColorValue(red: 0, green: 0, blue: 0, opacity: 1),
        dark: ColorValue(red: 1, green: 1, blue: 1, opacity: 1)
    )
}

/// An Event's colors in both appearances, for a view that follows the system appearance.
public struct EventColors: Hashable, Sendable {
    public var fill: AppearanceColors
    public var edge: AppearanceColors
    public var text: AppearanceColors
    public var detailText: AppearanceColors

    /// The colors of an Event in `calendarColor` drawn on the `surface` role of `palette`.
    public init(calendarColor: CalendarColor, surface: ColorRole = .background, palette: ColorPalette = .current) {
        let surfaceColors = palette[surface]
        func style(_ appearance: Appearance) -> EventStyle {
            let fallback = appearance == .light
                ? ColorValue(red: 1, green: 1, blue: 1, opacity: 1)
                : ColorValue(red: 0, green: 0, blue: 0, opacity: 1)
            return EventStyle(
                calendarColor: calendarColor,
                appearance: appearance,
                surface: surfaceColors?.value(in: appearance) ?? fallback
            )
        }
        let light = style(.light)
        let dark = style(.dark)
        fill = AppearanceColors(light: light.fill, dark: dark.fill)
        edge = AppearanceColors(light: light.edge, dark: dark.edge)
        text = AppearanceColors(light: light.text, dark: dark.text)
        detailText = AppearanceColors(light: light.detailText, dark: dark.detailText)
    }
}
