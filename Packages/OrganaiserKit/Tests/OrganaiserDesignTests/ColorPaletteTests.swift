@testable import OrganaiserDesign
import Testing

/// Every color role has a value. The roles the redesign and the Tracker do not name still match the first prototype:
/// for the others see `RedesignPaletteTests` and `TrackerColorTests`.
struct ColorPaletteTests {
    private let firstPrototypeRoles = ColorRole.allCases.filter {
        !TrackerColorTests.roles.contains($0) && ColorPalette.redesignColors[$0] == nil
    }

    @Test(arguments: [DesignPlatform.mac, .iPhone])
    func everyColorRoleHasALightAndADarkValue(platform: DesignPlatform) {
        let palette = ColorPalette.for(platform)

        let missing = ColorRole.allCases.filter { palette[$0] == nil }

        #expect(missing.isEmpty, "No light and dark value for \(missing)")
    }

    @Test func everyColorTokenOfTheFirstPrototypeIsAColorRole() throws {
        let missing = try PrototypeTokens.load().colorTokens.filter { ColorRole(token: $0) == nil }

        #expect(missing.isEmpty, "No color role for \(missing)")
    }

    @Test(arguments: [Appearance.light, .dark])
    func whatTheRedesignDoesNotNameMatchesTheFirstPrototype(appearance: Appearance) throws {
        let tokens = try PrototypeTokens.load()

        for role in firstPrototypeRoles {
            let expected = try tokens.value(of: role.token, on: .mac, in: appearance)
            let actual = try #require(ColorPalette.mac[role]).value(in: appearance)
            #expect(actual.isClose(to: expected), "\(role) \(appearance)")
        }
    }

    @Test func theMacAndTheIPhoneHaveTheSameColors() {
        #expect(ColorPalette.iPhone.colors == ColorPalette.mac.colors)
    }
}

extension ColorValue {
    func isClose(to other: ColorValue, tolerance: Double = 0.001) -> Bool {
        abs(red - other.red) < tolerance && abs(green - other.green) < tolerance
            && abs(blue - other.blue) < tolerance && abs(opacity - other.opacity) < tolerance
    }
}
