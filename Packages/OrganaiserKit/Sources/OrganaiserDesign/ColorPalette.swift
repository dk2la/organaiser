/// The light and dark value of every `ColorRole`, per platform: plain data, testable without rendering.
/// The redesign's colors (`redesignColors`) come from its prototype and the Tracker's from `trackerColors`; what
/// neither names still has its value from the first prototype's "Design tokens".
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

    public static let mac = ColorPalette(colors: [
        .dropTarget: AppearanceColors(light: .rgb(0xdde8fb), dark: .rgb(0x1d3150)),
        .calendarDropTarget: AppearanceColors(light: .rgb(0xeaf2ff), dark: .rgb(0x1a2a42)),
        .fieldNew: AppearanceColors(light: .rgb(0xf8f8fa), dark: .rgb(0x2a2a2d)),
        .segmentSelected: AppearanceColors(light: .rgb(0xffffff), dark: .rgb(0x5b5b5f)),
        .segmentSelectedText: AppearanceColors(light: .rgb(0x000000), dark: .rgb(0xffffff)),
        .windowEdge: AppearanceColors(light: .rgba(0, 0, 0, 0.12), dark: .rgba(255, 255, 255, 0.14)),
        .shadowCard: AppearanceColors(light: .rgba(0, 0, 0, 0.08), dark: .rgba(0, 0, 0, 0.4)),
        .shadowWindow: AppearanceColors(light: .rgba(0, 0, 0, 0.25), dark: .rgba(0, 0, 0, 0.6)),
        .shadowSheet: AppearanceColors(light: .rgba(0, 0, 0, 0.3), dark: .rgba(0, 0, 0, 0.6)),
        .textTranscript: AppearanceColors(light: .rgb(0x444444), dark: .rgb(0xd1d1d6)),
        .danger: AppearanceColors(light: .rgb(0xd70015), dark: .rgb(0xff6961)),
        .fieldBorderDashed: AppearanceColors(light: .rgb(0xc7c7cc), dark: .rgb(0x545458)),
        .onCapture: AppearanceColors(light: .rgb(0xffffff), dark: .rgb(0xffffff)),
        .captureShadow: AppearanceColors(light: .rgba(255, 59, 48, 0.35), dark: .rgba(255, 69, 58, 0.45)),
        .onToday: AppearanceColors(light: .rgb(0xffffff), dark: .rgb(0xffffff)),
        .processing: AppearanceColors(light: .rgb(0xaf52de), dark: .rgb(0xbf5af2)),
        .untriaged: AppearanceColors(light: .rgb(0xc7c7cc), dark: .rgb(0x636366)),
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
        .onChipSelected: AppearanceColors(light: .rgb(0xffffff), dark: .rgb(0x1d1d1f))
    ]).overriding(trackerColors).overriding(redesignColors)

    /// The redesign looks the same on both.
    public static let iPhone = mac

    private func overriding(_ overrides: [ColorRole: AppearanceColors]) -> ColorPalette {
        ColorPalette(colors: colors.merging(overrides) { _, override in override })
    }
}
