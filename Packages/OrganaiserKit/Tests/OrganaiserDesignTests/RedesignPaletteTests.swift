import Foundation
@testable import OrganaiserDesign
import Testing

/// The colors of the redesign are those of its prototype, read from the custom properties in its CSS.
struct RedesignPaletteTests {
    /// The custom property of the prototype and the roles that stand for it.
    static let properties: [(name: String, roles: [ColorRole])] = [
        ("bg", [.background, .phoneBackground, .surface, .field, .control]),
        ("side", [.sidebar, .bar]),
        ("ink", [.text, .eventText, .onToast]),
        ("dim", [.textSecondary, .trackerTextSecondary, .taskKey]),
        ("faint", [.textTertiary, .textQuaternary]),
        ("line", [.separator, .hourLine, .controlBorder, .trackerBorder, .sheetEdge]),
        ("hov", [.rowHover, .trackerHover]),
        ("sel", [.sidebarSelected, .trackerHighlight]),
        ("pop", [.sheet, .spotlight, .toast]),
        ("acc", [.accent]),
        ("red", [.capture, .today, .nowLine])
    ]

    @Test(arguments: properties.indices)
    func theRolesHaveTheColorsOfThePrototype(index: Int) throws {
        let property = Self.properties[index]
        let expected = try Self.colors(of: property.name)
        for role in property.roles {
            let actual = try #require(ColorPalette.mac[role])
            #expect(actual.light.isClose(to: expected.light), "\(role) light")
            #expect(actual.dark.isClose(to: expected.dark), "\(role) dark")
        }
    }

    /// Both colors of `--name:light-dark(…,…)`.
    private static func colors(of name: String) throws -> AppearanceColors {
        let html = try String(contentsOf: PrototypeTokens.folder.appending(path: "organaiser-redesign.prototype.html"),
                              encoding: .utf8)
        let start = try #require(html.range(of: "--\(name):light-dark("))
        let rest = html[start.upperBound...]
        let end = try #require(rest.range(of: ");--") ?? rest.range(of: ")}"))
        let values = rest[..<end.lowerBound].split(separator: /,(?=#|rgba)/).map(String.init)
        try #require(values.count == 2)
        // CSS may leave out the zero of ".035".
        let readable = values.map { $0.replacing(",.", with: ",0.") }
        return AppearanceColors(
            light: try PrototypeTokens.parseColor(readable[0], token: name),
            dark: try PrototypeTokens.parseColor(readable[1], token: name))
    }
}
