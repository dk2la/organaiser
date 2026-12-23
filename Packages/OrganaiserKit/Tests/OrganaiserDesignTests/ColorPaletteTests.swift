import OrganaiserDesign
import Testing

/// The semantic color roles match the signed-off prototype: iteration 3 light, iteration 4 dark,
/// with the iPhone's own surfaces. The Tracker's own roles are not in the prototype: see `TrackerColorTests`.
struct ColorPaletteTests {
    private let prototypeRoles = ColorRole.allCases.filter { !TrackerColorTests.roles.contains($0) }

    @Test(arguments: [DesignPlatform.mac, .iPhone])
    func everyColorRoleHasALightAndADarkValue(platform: DesignPlatform) {
        let palette = ColorPalette.for(platform)

        let missing = ColorRole.allCases.filter { palette[$0] == nil }

        #expect(missing.isEmpty, "No light and dark value for \(missing)")
    }

    @Test func everyColorTokenOfThePrototypeIsAColorRole() throws {
        let tokens = try PrototypeTokens.load()

        let missing = tokens.colorTokens.filter { ColorRole(token: $0) == nil }

        #expect(missing.isEmpty, "No color role for \(missing)")
        #expect(prototypeRoles.count == tokens.colorTokens.count)
    }

    @Test(arguments: [DesignPlatform.mac, .iPhone], [Appearance.light, .dark])
    func everyColorRoleMatchesThePrototype(platform: DesignPlatform, appearance: Appearance) throws {
        let tokens = try PrototypeTokens.load()
        let palette = ColorPalette.for(platform)

        for role in prototypeRoles {
            let expected = try tokens.value(of: role.token, on: platform, in: appearance)
            let actual = try #require(palette[role]).value(in: appearance)
            #expect(actual.isClose(to: expected), "\(role) \(appearance) on \(platform)")
        }
    }

    @Test func theIPhoneHasItsOwnDarkSurfaces() throws {
        // iOS systemBackground is black in dark mode and cards sit on grouped cells (#1c1c1e).
        let black = ColorValue(red: 0, green: 0, blue: 0, opacity: 1)
        let groupedCell = ColorValue(red: 28.0 / 255, green: 28.0 / 255, blue: 30.0 / 255, opacity: 1)

        #expect(try #require(ColorPalette.iPhone[.background]).dark == black)
        #expect(try #require(ColorPalette.iPhone[.card]).dark == groupedCell)
        #expect(try #require(ColorPalette.mac[.card]).dark != groupedCell)
    }
}

extension ColorValue {
    func isClose(to other: ColorValue, tolerance: Double = 0.001) -> Bool {
        abs(red - other.red) < tolerance && abs(green - other.green) < tolerance
            && abs(blue - other.blue) < tolerance && abs(opacity - other.opacity) < tolerance
    }
}
