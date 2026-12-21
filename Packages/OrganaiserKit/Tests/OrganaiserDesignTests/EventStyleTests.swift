import OrganaiserCore
import OrganaiserDesign
import Testing

/// An Event's look from its calendar's color: a soft fill, a solid edge and text that stays readable
/// on any calendar color, in light and dark (spec #44, ticket #50).
struct EventStyleTests {
    static let calendarColors: [(name: String, color: CalendarColor)] = [
        ("pale yellow", CalendarColor(red: 1, green: 1, blue: 0.6)),
        ("saturated yellow", CalendarColor(red: 1, green: 0.8, blue: 0)),
        ("saturated blue", CalendarColor(red: 0.04, green: 0.52, blue: 1)),
        ("saturated red", CalendarColor(red: 1, green: 0.23, blue: 0.19)),
        ("saturated green", CalendarColor(red: 0.2, green: 0.78, blue: 0.35)),
        ("dark navy", CalendarColor(red: 0, green: 0, blue: 0.3)),
        ("black", CalendarColor(red: 0, green: 0, blue: 0)),
        ("white", CalendarColor(red: 1, green: 1, blue: 1)),
        ("gray", .gray),
        ("translucent orange", CalendarColor(red: 1, green: 0.6, blue: 0.2, alpha: 0.4))
    ]

    /// The backgrounds an Event block sits on: the Mac window, today's column and the iPhone background.
    static let surfaces = [
        Surface(name: "Mac window", role: .background, palette: .mac),
        Surface(name: "Mac today column", role: .todayColumn, palette: .mac),
        Surface(name: "iPhone background", role: .background, palette: .iPhone)
    ]

    static let cases = calendarColors.flatMap { color in
        surfaces.flatMap { surface in
            Appearance.allCases.map { appearance in
                CaseOf(
                    name: "\(color.name) on \(surface.name), \(appearance)",
                    color: color.color, surface: surface, appearance: appearance
                )
            }
        }
    }

    struct Surface: Sendable {
        let name: String
        let role: ColorRole
        let palette: ColorPalette
    }

    struct CaseOf: CustomTestStringConvertible, Sendable {
        let name: String
        let color: CalendarColor
        let surface: Surface
        let appearance: Appearance
        var testDescription: String { name }

        var background: ColorValue {
            surface.palette[surface.role]!.value(in: appearance) // swiftlint:disable:this force_unwrapping
        }

        var style: EventStyle {
            EventStyle(calendarColor: color, appearance: appearance, surface: background)
        }
    }

    @Test(arguments: cases)
    func theTitleIsReadableOnTheFill(_ test: CaseOf) {
        let style = test.style
        #expect(style.text.contrastRatio(with: style.fill) >= 4.5)
    }

    @Test(arguments: cases)
    func theTimeLineIsReadableOnTheFill(_ test: CaseOf) {
        let style = test.style
        #expect(style.detailText.composited(over: style.fill).contrastRatio(with: style.fill) >= 3)
    }

    @Test(arguments: cases)
    func theFillIsOpaqueAndTheEdgeIsTheCalendarColor(_ test: CaseOf) {
        let style = test.style
        #expect(style.fill.opacity == 1)
        let edge = ColorValue(red: test.color.red, green: test.color.green, blue: test.color.blue, opacity: 1)
        #expect(style.edge == edge)
    }

    @Test(arguments: cases)
    func theFillIsSofterThanTheEdge(_ test: CaseOf) {
        // Closer to the background than the full calendar color is.
        let style = test.style
        let fillToBackground = style.fill.contrastRatio(with: test.background)
        let edgeToBackground = style.edge.contrastRatio(with: test.background)
        #expect(fillToBackground <= edgeToBackground + 0.0001)
    }

    @Test func thePrototypesPersonalCalendarGetsThePrototypesFill() {
        // Prototype: color-mix(in srgb, #0a84ff 13.3%, transparent) on white; 32% on #1e1e1e in dark.
        let blue = CalendarColor(red: 10 / 255, green: 132 / 255, blue: 1)
        let white = ColorValue(red: 1, green: 1, blue: 1, opacity: 1)
        let dark = ColorValue(red: 30 / 255, green: 30 / 255, blue: 30 / 255, opacity: 1)

        let light = EventStyle(calendarColor: blue, appearance: .light, surface: white)
        #expect(light.fill.isClose(to: ColorValue(red: 0.8722, green: 0.9358, blue: 1, opacity: 1), tolerance: 0.001))
        #expect(light.text == ColorValue(red: 0x1d / 255, green: 0x1d / 255, blue: 0x1f / 255, opacity: 1))

        let darkStyle = EventStyle(calendarColor: blue, appearance: .dark, surface: dark)
        #expect(darkStyle.fill.isClose(
            to: ColorValue(red: 0.0925, green: 0.2457, blue: 0.4000, opacity: 1), tolerance: 0.001
        ))
        #expect(darkStyle.text == ColorValue(red: 0xf5 / 255, green: 0xf5 / 255, blue: 0xf7 / 255, opacity: 1))
    }

    @Test func theAppearanceColorsHoldTheLightAndDarkStyle() {
        let blue = CalendarColor(red: 10 / 255, green: 132 / 255, blue: 1)
        let colors = EventColors(calendarColor: blue, surface: .background, palette: .mac)
        let white = ColorValue(red: 1, green: 1, blue: 1, opacity: 1)
        let dark = ColorValue(red: 30 / 255, green: 30 / 255, blue: 30 / 255, opacity: 1)

        #expect(colors.fill.light == EventStyle(calendarColor: blue, appearance: .light, surface: white).fill)
        #expect(colors.fill.dark == EventStyle(calendarColor: blue, appearance: .dark, surface: dark).fill)
        #expect(colors.edge.light == colors.edge.dark)
    }
}
