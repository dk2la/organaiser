import OrganaiserCore
import OrganaiserDesign
import Testing

/// The Tracker's own colors: not from the prototype, so they are listed here and checked for contrast on
/// every surface and state a row or card can have.
struct TrackerColorTests {
    /// Every role that is not a prototype token. A new one has to be added here and to a contrast test.
    static let roles: Set<ColorRole> = Set<ColorRole>([
        .trackerTextSecondary, .trackerBorder, .trackerHover, .trackerHighlight, .trackerGroupHeader,
        .trackerStatusIdle, .trackerStatusStarted, .trackerStatusCompleted,
        .trackerPriority, .trackerPriorityUnfilled, .trackerPriorityUrgent,
        .trackerDateDue, .trackerDateSoon, .trackerBlocked,
        .trackerSwipeComplete, .trackerSwipePlan, .trackerSwipeTrash
    ]).union(LabelColor.allCases.map(\.role))

    private static let texts: [ColorRole] = [.text, .trackerTextSecondary, .trackerDateDue, .trackerDateSoon]
    private static let icons: [ColorRole] = [
        .trackerStatusIdle, .trackerStatusStarted, .trackerStatusCompleted, .trackerPriority, .trackerPriorityUrgent,
        .trackerBlocked
    ] + LabelColor.allCases.map(\.role)

    @Test(arguments: [DesignPlatform.mac, .iPhone], [Appearance.light, .dark])
    func textAndIconsAreReadableInEveryState(platform: DesignPlatform, appearance: Appearance) throws {
        for (name, surface) in try surfaces(platform, appearance) {
            for role in Self.texts {
                let ratio = try color(role, platform, appearance).contrastRatio(with: surface)
                #expect(ratio >= 4.5, "\(role) on \(name): \(ratio)")
            }
            for role in Self.icons {
                let ratio = try color(role, platform, appearance).contrastRatio(with: surface)
                #expect(ratio >= 3, "\(role) on \(name): \(ratio)")
            }
        }
    }

    @Test(arguments: [DesignPlatform.mac, .iPhone], [Appearance.light, .dark])
    func sidebarTextIsReadable(platform: DesignPlatform, appearance: Appearance) throws {
        let window = try color(.background, platform, appearance)
        let sidebar = try color(.sidebar, platform, appearance).composited(over: window)
        let selected = try color(.sidebarSelected, platform, appearance).composited(over: sidebar)

        for surface in [sidebar, selected] {
            for role in [ColorRole.text, .trackerTextSecondary] {
                let ratio = try color(role, platform, appearance).contrastRatio(with: surface)
                #expect(ratio >= 4.5, "\(role): \(ratio)")
            }
        }
    }

    /// The symbols of the swipe actions are white, whatever is behind them.
    @Test(arguments: [ColorRole.trackerSwipeComplete, .trackerSwipePlan, .trackerSwipeTrash], [Appearance.light, .dark])
    func swipeActionsAreReadable(role: ColorRole, appearance: Appearance) throws {
        let white = ColorValue(red: 1, green: 1, blue: 1, opacity: 1)
        #expect(try color(role, .iPhone, appearance).contrastRatio(with: white) >= 4.5)
    }

    /// The surfaces a row, card or header sits on, alone and under each state's fill.
    private func surfaces(
        _ platform: DesignPlatform, _ appearance: Appearance
    ) throws -> [(String, ColorValue)] {
        // The default accent: #007aff in light, #0a84ff in dark.
        let accent = appearance == .light
            ? ColorValue(red: 0, green: 0x7a / 255.0, blue: 1, opacity: TrackerItemStyle.accentFillOpacity)
            : ColorValue(red: 10 / 255.0, green: 0x84 / 255.0, blue: 1, opacity: TrackerItemStyle.accentFillOpacity)
        var result = [("trackerGroupHeader", try color(.trackerGroupHeader, platform, appearance))]
        for role in [ColorRole.background, .card] {
            let base = try color(role, platform, appearance)
            result.append(("\(role)", base))
            result.append(("\(role) selected", accent.composited(over: base)))
            for state in [ColorRole.trackerHover, .trackerHighlight] {
                result.append(("\(role) \(state)", try color(state, platform, appearance).composited(over: base)))
            }
        }
        return result
    }

    private func color(
        _ role: ColorRole, _ platform: DesignPlatform, _ appearance: Appearance
    ) throws -> ColorValue {
        try #require(ColorPalette.for(platform)[role]).value(in: appearance)
    }
}
