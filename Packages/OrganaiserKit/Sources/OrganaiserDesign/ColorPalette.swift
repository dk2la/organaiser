/// The light and dark value of every `ColorRole`, per platform: plain data, testable without rendering.
/// Values come from the prototype's "Design tokens" (iteration 3 light, iteration 4 dark), except the
/// Tracker's (`trackerColors`).
public struct ColorPalette: Sendable {
    public let colors: [ColorRole: AppearanceColors]

    public subscript(role: ColorRole) -> AppearanceColors? {
        colors[role]
    }

    /// The palette a platform uses.
    public static func `for`(_ platform: DesignPlatform) -> ColorPalette {
        switch platform {
        case .mac: mac
        case .iPhone: iPhone
        }
    }

    /// The palette of the platform this code runs on.
    public static var current: ColorPalette { .for(.current) }

    /// The Mac palette, also the base of the iPhone one.
    public static let mac = ColorPalette(colors: [
        .background: AppearanceColors(light: .rgb(0xffffff), dark: .rgb(0x1e1e1e)),
        .sidebar: AppearanceColors(light: .rgba(240, 240, 245, 0.96), dark: .rgba(40, 40, 43, 0.96)),
        .sidebarSelected: AppearanceColors(light: .rgb(0xdcdce3), dark: .rgba(255, 255, 255, 0.14)),
        .sidebarSelectedSecondary: AppearanceColors(light: .rgb(0xe6e6ec), dark: .rgba(255, 255, 255, 0.08)),
        .surface: AppearanceColors(light: .rgb(0xf5f5f7), dark: .rgb(0x161617)),
        .column: AppearanceColors(light: .rgb(0xebebef), dark: .rgb(0x262628)),
        .dropTarget: AppearanceColors(light: .rgb(0xdde8fb), dark: .rgb(0x1d3150)),
        .calendarDropTarget: AppearanceColors(light: .rgb(0xeaf2ff), dark: .rgb(0x1a2a42)),
        .card: AppearanceColors(light: .rgb(0xffffff), dark: .rgb(0x2c2c2e)),
        .sheet: AppearanceColors(light: .rgb(0xffffff), dark: .rgb(0x2a2a2c)),
        .spotlight: AppearanceColors(light: .rgba(250, 250, 252, 0.98), dark: .rgba(38, 38, 40, 0.98)),
        .control: AppearanceColors(light: .rgb(0xffffff), dark: .rgb(0x3a3a3c)),
        .field: AppearanceColors(light: .rgb(0xffffff), dark: .rgb(0x232325)),
        .fieldNew: AppearanceColors(light: .rgb(0xf8f8fa), dark: .rgb(0x2a2a2d)),
        .segment: AppearanceColors(light: .rgb(0xececf0), dark: .rgb(0x2c2c2e)),
        .segmentSelected: AppearanceColors(light: .rgb(0xffffff), dark: .rgb(0x5b5b5f)),
        .segmentText: AppearanceColors(light: .rgb(0x555555), dark: .rgb(0xc7c7cc)),
        .segmentSelectedText: AppearanceColors(light: .rgb(0x000000), dark: .rgb(0xffffff)),
        .rowHover: AppearanceColors(light: .rgb(0xf7f9ff), dark: .rgb(0x24282f)),
        .hourLine: AppearanceColors(light: .rgb(0xf0f0f2), dark: .rgb(0x2c2c2e)),
        .todayColumn: AppearanceColors(light: .rgb(0xfafbff), dark: .rgb(0x212329)),
        .todayColumnLine: AppearanceColors(light: .rgb(0xeef0f5), dark: .rgb(0x2e3038)),
        .noteSelected: AppearanceColors(light: .rgb(0xfbe9a8), dark: .rgb(0x5c4c17)),
        .notePaper: AppearanceColors(light: .rgb(0xfffefa), dark: .rgb(0x1f1e1b)),
        .overlay: AppearanceColors(light: .rgba(0, 0, 0, 0.18), dark: .rgba(0, 0, 0, 0.45)),
        .toast: AppearanceColors(light: .rgb(0x1d1d1f), dark: .rgb(0x3a3a3c)),
        .onToast: AppearanceColors(light: .rgb(0xffffff), dark: .rgb(0xffffff)),
        .windowEdge: AppearanceColors(light: .rgba(0, 0, 0, 0.12), dark: .rgba(255, 255, 255, 0.14)),
        .sheetEdge: AppearanceColors(light: .rgba(0, 0, 0, 0.1), dark: .rgba(255, 255, 255, 0.12)),
        .shadowCard: AppearanceColors(light: .rgba(0, 0, 0, 0.08), dark: .rgba(0, 0, 0, 0.4)),
        .shadowWindow: AppearanceColors(light: .rgba(0, 0, 0, 0.25), dark: .rgba(0, 0, 0, 0.6)),
        .shadowSheet: AppearanceColors(light: .rgba(0, 0, 0, 0.3), dark: .rgba(0, 0, 0, 0.6)),
        .text: AppearanceColors(light: .rgb(0x1d1d1f), dark: .rgb(0xf5f5f7)),
        .textSecondary: AppearanceColors(light: .rgb(0x86868b), dark: .rgb(0x98989d)),
        .textTertiary: AppearanceColors(light: .rgb(0xaeaeb2), dark: .rgb(0x6e6e73)),
        .textQuaternary: AppearanceColors(light: .rgb(0xc7c7cc), dark: .rgb(0x48484a)),
        .textLabel: AppearanceColors(light: .rgb(0x555555), dark: .rgb(0xaeaeb2)),
        .textTranscript: AppearanceColors(light: .rgb(0x444444), dark: .rgb(0xd1d1d6)),
        .taskKey: AppearanceColors(light: .rgb(0x6e6e73), dark: .rgb(0xa1a1a6)),
        .onAccent: AppearanceColors(light: .rgb(0xffffff), dark: .rgb(0xffffff)),
        .danger: AppearanceColors(light: .rgb(0xd70015), dark: .rgb(0xff6961)),
        .separator: AppearanceColors(light: .rgb(0xe5e5ea), dark: .rgb(0x38383a)),
        .separatorSecondary: AppearanceColors(light: .rgb(0xf0f0f2), dark: .rgb(0x2c2c2e)),
        .controlBorder: AppearanceColors(light: .rgb(0xd2d2d7), dark: .rgb(0x4a4a4d)),
        .fieldBorderDashed: AppearanceColors(light: .rgb(0xc7c7cc), dark: .rgb(0x545458)),
        .capture: AppearanceColors(light: .rgb(0xff3b30), dark: .rgb(0xff453a)),
        .onCapture: AppearanceColors(light: .rgb(0xffffff), dark: .rgb(0xffffff)),
        .captureShadow: AppearanceColors(light: .rgba(255, 59, 48, 0.35), dark: .rgba(255, 69, 58, 0.45)),
        .today: AppearanceColors(light: .rgb(0xff3b30), dark: .rgb(0xff453a)),
        .onToday: AppearanceColors(light: .rgb(0xffffff), dark: .rgb(0xffffff)),
        .nowLine: AppearanceColors(light: .rgb(0xff3b30), dark: .rgb(0xff453a)),
        .processing: AppearanceColors(light: .rgb(0xaf52de), dark: .rgb(0xbf5af2)),
        .untriaged: AppearanceColors(light: .rgb(0xc7c7cc), dark: .rgb(0x636366)),
        .eventText: AppearanceColors(light: .rgb(0x1d1d1f), dark: .rgb(0xf5f5f7)),
        .pillNeutralBackground: AppearanceColors(light: .rgb(0xf2f2f7), dark: .rgb(0x3a3a3c)),
        .pillNeutralText: AppearanceColors(light: .rgb(0x555555), dark: .rgb(0xc7c7cc)),
        .pillOverdueBackground: AppearanceColors(light: .rgb(0xffe5e3), dark: .rgba(255, 69, 58, 0.22)),
        .pillOverdueText: AppearanceColors(light: .rgb(0xd70015), dark: .rgb(0xff6961)),
        .pillDueSoonBackground: AppearanceColors(light: .rgb(0xfff1dc), dark: .rgba(255, 159, 10, 0.2)),
        .pillDueSoonText: AppearanceColors(light: .rgb(0xb25000), dark: .rgb(0xffb340)),
        .pillPlannedBackground: AppearanceColors(light: .rgb(0xe5f0ff), dark: .rgba(10, 132, 255, 0.24)),
        .pillPlannedText: AppearanceColors(light: .rgb(0x0060df), dark: .rgb(0x64a8ff)),
        .pillSuccessBackground: AppearanceColors(light: .rgb(0xe3f7e8), dark: .rgba(48, 209, 88, 0.2)),
        .pillSuccessText: AppearanceColors(light: .rgb(0x1b7f35), dark: .rgb(0x5fd97a)),
        .pillAgentBackground: AppearanceColors(light: .rgb(0xf4eefe), dark: .rgba(191, 90, 242, 0.22)),
        .pillAgentText: AppearanceColors(light: .rgb(0x6b3fa0), dark: .rgb(0xd49cf5)),
        .priorityHigh: AppearanceColors(light: .rgb(0xff3b30), dark: .rgb(0xff453a)),
        .priorityMedium: AppearanceColors(light: .rgb(0xff9f0a), dark: .rgb(0xff9f0a)),
        .priorityLow: AppearanceColors(light: .rgb(0x8e8e93), dark: .rgb(0x98989d)),
        .priorityNone: AppearanceColors(light: .rgb(0xaeaeb2), dark: .rgb(0x636366)),
        .proposalEvent: AppearanceColors(light: .rgb(0x30b0c7), dark: .rgb(0x40c8e0)),
        .proposalTask: AppearanceColors(light: .rgb(0x0a84ff), dark: .rgb(0x0a84ff)),
        .proposalNote: AppearanceColors(light: .rgb(0xffcc00), dark: .rgb(0xffd60a)),
        .proposalProject: AppearanceColors(light: .rgb(0xaf52de), dark: .rgb(0xbf5af2)),
        .proposalConfirmed: AppearanceColors(light: .rgb(0x34c759), dark: .rgb(0x30d158)),
        .proposalConfirmedBackground: AppearanceColors(light: .rgb(0xf3fbf5), dark: .rgb(0x1b2a20)),
        .chip: AppearanceColors(light: .rgb(0xf2f2f7), dark: .rgb(0x3a3a3c)),
        .chipText: AppearanceColors(light: .rgb(0x666666), dark: .rgb(0xc7c7cc)),
        .chipSelected: AppearanceColors(light: .rgb(0x1d1d1f), dark: .rgb(0xf5f5f7)),
        .onChipSelected: AppearanceColors(light: .rgb(0xffffff), dark: .rgb(0x1d1d1f)),
        .phoneBackground: AppearanceColors(light: .rgb(0xffffff), dark: .rgb(0x000000)),
        .bar: AppearanceColors(light: .rgba(249, 249, 249, 0.94), dark: .rgba(22, 22, 23, 0.94)),
        .tabInactive: AppearanceColors(light: .rgb(0x8e8e93), dark: .rgb(0x8e8e93)),
        .groupedBackground: AppearanceColors(light: .rgb(0xf2f2f7), dark: .rgb(0x000000)),
        .groupedCell: AppearanceColors(light: .rgb(0xffffff), dark: .rgb(0x1c1c1e))
    ]).overriding(trackerColors)

    /// The iPhone palette: iOS surfaces differ from macOS. systemBackground is black in dark mode and
    /// cards and sheets sit on grouped cells.
    public static let iPhone = mac.overriding([
        .background: mac.colors[.phoneBackground],
        .card: AppearanceColors(light: .rgb(0xffffff), dark: .rgb(0x1c1c1e)),
        .trackerGroupHeader: AppearanceColors(light: .rgb(0xf4f4f6), dark: .rgb(0x161618)),
        .surface: AppearanceColors(light: .rgb(0xf5f5f7), dark: .rgb(0x000000)),
        .sheet: AppearanceColors(light: .rgb(0xffffff), dark: .rgb(0x1c1c1e)),
        .spotlight: AppearanceColors(light: .rgba(250, 250, 252, 0.98), dark: .rgba(28, 28, 30, 0.98))
    ].compactMapValues { $0 })

    private func overriding(_ overrides: [ColorRole: AppearanceColors]) -> ColorPalette {
        ColorPalette(colors: colors.merging(overrides) { _, override in override })
    }
}
