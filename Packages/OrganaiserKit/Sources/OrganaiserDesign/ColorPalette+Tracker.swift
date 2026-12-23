extension ColorPalette {
    /// The Tracker's colors, after Linear: grays for almost everything, red and orange only for a Deadline
    /// that needs attention. `TrackerColorTests` checks their contrast.
    static let trackerColors: [ColorRole: AppearanceColors] = [
        .trackerTextSecondary: AppearanceColors(light: .rgb(0x5e5e63), dark: .rgb(0xb8b8be)),
        .trackerBorder: AppearanceColors(light: .rgba(0, 0, 0, 0.1), dark: .rgba(255, 255, 255, 0.1)),
        .trackerHover: AppearanceColors(light: .rgba(0, 0, 0, 0.03), dark: .rgba(255, 255, 255, 0.04)),
        .trackerHighlight: AppearanceColors(light: .rgba(0, 0, 0, 0.055), dark: .rgba(255, 255, 255, 0.075)),
        .trackerGroupHeader: AppearanceColors(light: .rgb(0xf4f4f6), dark: .rgb(0x272729)),
        .trackerStatusIdle: AppearanceColors(light: .rgb(0x77777d), dark: .rgb(0x98989e)),
        .trackerStatusStarted: AppearanceColors(light: .rgb(0xb86e00), dark: .rgb(0xf2c14a)),
        .trackerStatusCompleted: AppearanceColors(light: .rgb(0x5e6ad2), dark: .rgb(0x8b95f0)),
        .trackerPriority: AppearanceColors(light: .rgb(0x5f5f65), dark: .rgb(0xb4b4ba)),
        .trackerPriorityUnfilled: AppearanceColors(light: .rgba(0, 0, 0, 0.18), dark: .rgba(255, 255, 255, 0.22)),
        .trackerPriorityUrgent: AppearanceColors(light: .rgb(0xd9480f), dark: .rgb(0xff8a4c)),
        .trackerDateDue: AppearanceColors(light: .rgb(0xc70013), dark: .rgb(0xff8a84)),
        .trackerDateSoon: AppearanceColors(light: .rgb(0xa34800), dark: .rgb(0xffb340)),
        .trackerBlocked: AppearanceColors(light: .rgb(0xc2410c), dark: .rgb(0xff8a5c)),
        .trackerSwipeComplete: AppearanceColors(light: .rgb(0x5e6ad2), dark: .rgb(0x5e6ad2)),
        .trackerSwipePlan: AppearanceColors(light: .rgb(0x9a5f00), dark: .rgb(0x9a5f00)),
        .trackerSwipeTrash: AppearanceColors(light: .rgb(0xd0211c), dark: .rgb(0xd0211c))
    ].merging(labelColors) { $1 }

    /// Dots beside the label's name: strong enough to be seen on every row, at about the same weight.
    private static let labelColors: [ColorRole: AppearanceColors] = [
        .trackerLabelGray: AppearanceColors(light: .rgb(0x7c7c82), dark: .rgb(0x9a9aa0)),
        .trackerLabelRed: AppearanceColors(light: .rgb(0xd9363e), dark: .rgb(0xf2666c)),
        .trackerLabelOrange: AppearanceColors(light: .rgb(0xd2600c), dark: .rgb(0xf28c4b)),
        .trackerLabelYellow: AppearanceColors(light: .rgb(0xb27d00), dark: .rgb(0xe6bf3c)),
        .trackerLabelGreen: AppearanceColors(light: .rgb(0x2b8a3e), dark: .rgb(0x5fbf72)),
        .trackerLabelTeal: AppearanceColors(light: .rgb(0x0b8484), dark: .rgb(0x3fbdbd)),
        .trackerLabelBlue: AppearanceColors(light: .rgb(0x2f6fe4), dark: .rgb(0x6ea3f7)),
        .trackerLabelPurple: AppearanceColors(light: .rgb(0x7d57d6), dark: .rgb(0xa98bf0)),
        .trackerLabelPink: AppearanceColors(light: .rgb(0xcc3f8f), dark: .rgb(0xec79b5))
    ]
}
