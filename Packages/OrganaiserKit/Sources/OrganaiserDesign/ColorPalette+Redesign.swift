extension ColorPalette {
    /// The colors of the redesign (#113), one per custom property of `prototype/organaiser-redesign.prototype.html`:
    /// `--bg`, `--side`, `--ink`, `--dim`, `--faint`, `--line`, `--hov`, `--sel`, `--pop`, `--acc` and `--red`.
    /// They are the same on the Mac and the iPhone. `RedesignPaletteTests` reads the prototype and compares.
    static let redesignColors: [ColorRole: AppearanceColors] = {
        let background = AppearanceColors(light: .rgb(0xffffff), dark: .rgb(0x1b1b1d))
        let side = AppearanceColors(light: .rgb(0xf4f4f6), dark: .rgb(0x141416))
        let ink = AppearanceColors(light: .rgb(0x1d1d1f), dark: .rgb(0xededf0))
        let dim = AppearanceColors(light: .rgb(0x5e5e63), dark: .rgb(0xa5a5ad))
        let faint = AppearanceColors(light: .rgb(0x8a8a90), dark: .rgb(0x74747c))
        let line = AppearanceColors(light: .rgb(0xe6e6ea), dark: .rgb(0x2b2b2f))
        let hover = AppearanceColors(light: .rgba(0, 0, 0, 0.035), dark: .rgba(255, 255, 255, 0.04))
        let selected = AppearanceColors(light: .rgba(0, 0, 0, 0.065), dark: .rgba(255, 255, 255, 0.085))
        let popover = AppearanceColors(light: .rgb(0xffffff), dark: .rgb(0x242427))
        let accent = AppearanceColors(light: .rgb(0x5e6ad2), dark: .rgb(0x8b95f0))
        let red = AppearanceColors(light: .rgb(0xe5342a), dark: .rgb(0xff5a50))
        return [
            .background: background, .phoneBackground: background, .surface: background, .todayColumn: background,
            .groupedBackground: background, .field: background, .control: background,
            .sidebar: side, .column: side, .bar: side, .trackerGroupHeader: side, .segment: side,
            .text: ink, .eventText: ink,
            .textSecondary: dim, .trackerTextSecondary: dim, .taskKey: dim, .textLabel: dim, .segmentText: dim,
            .textTertiary: faint, .textQuaternary: faint, .tabInactive: faint,
            .separator: line, .separatorSecondary: line, .hourLine: line, .todayColumnLine: line,
            .controlBorder: line, .trackerBorder: line, .sheetEdge: line,
            .rowHover: hover, .trackerHover: hover,
            .sidebarSelected: selected, .sidebarSelectedSecondary: selected, .trackerHighlight: selected,
            .sheet: popover, .spotlight: popover, .card: popover, .groupedCell: popover, .toast: popover,
            .onToast: ink,
            .accent: accent, .onAccent: AppearanceColors(light: .rgb(0xffffff), dark: .rgb(0x15151a)),
            .capture: red, .today: red, .nowLine: red,
            .overlay: AppearanceColors(light: .rgba(0, 0, 0, 0.12), dark: .rgba(0, 0, 0, 0.38))
        ]
    }()
}
