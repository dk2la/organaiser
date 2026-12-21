import OrganaiserDesign
import SwiftUI
import Testing

/// `role.color` is one SwiftUI color that follows the system appearance on macOS and iOS.
@MainActor
struct ColorBridgeTests {
    @Test(arguments: [(Appearance.light, ColorScheme.light), (.dark, .dark)])
    func aRoleColorResolvesToTheValueOfTheAppearance(appearance: Appearance, scheme: ColorScheme) throws {
        var environment = EnvironmentValues()
        environment.colorScheme = scheme

        for role in ColorRole.allCases {
            let expected = try #require(ColorPalette.current[role]).value(in: appearance)
            let resolved = role.color.resolve(in: environment)
            let actual = ColorValue(
                red: Double(resolved.red),
                green: Double(resolved.green),
                blue: Double(resolved.blue),
                opacity: Double(resolved.opacity)
            )
            #expect(actual.isClose(to: expected, tolerance: 0.002), "\(role) in \(appearance)")
        }
    }

    @Test func lightAndDarkResolveDifferentlyForTheCaptureRed() {
        var light = EnvironmentValues()
        light.colorScheme = .light
        var dark = EnvironmentValues()
        dark.colorScheme = .dark

        // #ff3b30 in light, #ff453a in dark.
        #expect(ColorRole.capture.color.resolve(in: light) != ColorRole.capture.color.resolve(in: dark))
    }
}
