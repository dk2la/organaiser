import Foundation
import OrganaiserDesign

/// The design tokens of the first prototype (`prototype/organizer-mvp.prototype.html`),
/// read straight from its CSS custom properties: the independent source of truth the palette is checked against.
struct PrototypeTokens {
    /// Token name (without the leading `--`) to its value, per block.
    let light: [String: String]
    let dark: [String: String]
    /// `.phone{…}`: iPhone overrides in both appearances.
    let iPhone: [String: String]
    /// `:root[data-theme=dark] .phone{…}`: iPhone overrides in the dark appearance only.
    let iPhoneDark: [String: String]

    /// Tokens in the prototype that are not color roles: the prototype's own desk, the Event fill share
    /// (a percentage, used by the calendar color bridge) and the accent, which stays the system accent. The paper and
    /// the yellow selection of Notes went away with the redesign (#113).
    static let notColorRoles: Set<String> = ["desk-top", "desk-bottom", "desk-label", "event-fill", "color-accent",
                                             "color-note-paper", "color-note-selected"]

    /// The folder with the prototypes.
    static let folder = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent() // Support
        .deletingLastPathComponent() // OrganaiserDesignTests
        .deletingLastPathComponent() // Tests
        .deletingLastPathComponent() // OrganaiserKit
        .deletingLastPathComponent() // Packages
        .deletingLastPathComponent()
        .appending(path: "prototype")

    static func load() throws -> PrototypeTokens {
        let file = folder.appending(path: "organizer-mvp.prototype.html")
        let html = try String(contentsOf: file, encoding: .utf8)
        return PrototypeTokens(
            light: try block(after: ":root{color-scheme:light;", in: html),
            dark: try block(after: ":root[data-theme=dark]{color-scheme:dark;", in: html),
            iPhone: try block(after: "\n.phone{", in: html),
            iPhoneDark: try block(after: ":root[data-theme=dark] .phone{", in: html)
        )
    }

    /// Every token that names a color role.
    var colorTokens: [String] {
        light.keys.filter { !Self.notColorRoles.contains($0) }.sorted()
    }

    /// The value the prototype gives a token on a platform in an appearance, with the iPhone overrides applied.
    func value(of token: String, on platform: DesignPlatform, in appearance: Appearance) throws -> ColorValue {
        var raw = appearance == .light ? light[token] : dark[token]
        if platform == .iPhone {
            raw = (appearance == .dark ? iPhoneDark[token] : nil) ?? iPhone[token] ?? raw
        }
        guard var text = raw else { throw TokenError.missing(token) }
        if text.hasPrefix("var(--"), text.hasSuffix(")") {
            let referenced = String(text.dropFirst("var(--".count).dropLast())
            return try value(of: referenced, on: platform, in: appearance)
        }
        text = text.trimmingCharacters(in: .whitespaces)
        return try Self.parseColor(text, token: token)
    }

    private static func block(after marker: String, in html: String) throws -> [String: String] {
        guard let start = html.range(of: marker) else { throw TokenError.missing(marker) }
        guard let end = html[start.upperBound...].firstIndex(of: "}") else { throw TokenError.missing(marker) }
        let body = html[start.upperBound..<end]
        // Drop comments, then split declarations.
        let uncommented = body.replacing(/\/\*.*?\*\//.dotMatchesNewlines(), with: "")
        var tokens: [String: String] = [:]
        for declaration in uncommented.split(separator: ";") {
            let parts = declaration.split(separator: ":", maxSplits: 1)
            guard parts.count == 2 else { continue }
            let name = parts[0].trimmingCharacters(in: .whitespacesAndNewlines)
            guard name.hasPrefix("--") else { continue }
            tokens[String(name.dropFirst(2))] = parts[1].trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return tokens
    }

    static func parseColor(_ text: String, token: String) throws -> ColorValue {
        if text.hasPrefix("#") {
            var hex = String(text.dropFirst())
            if hex.count == 3 { hex = hex.map { "\($0)\($0)" }.joined() }
            guard hex.count == 6, let number = UInt32(hex, radix: 16) else { throw TokenError.unreadable(token, text) }
            return ColorValue(
                red: Double((number >> 16) & 0xff) / 255,
                green: Double((number >> 8) & 0xff) / 255,
                blue: Double(number & 0xff) / 255,
                opacity: 1
            )
        }
        if let match = text.wholeMatch(of: /rgba\(\s*(\d+)\s*,\s*(\d+)\s*,\s*(\d+)\s*,\s*([\d.]+)\s*\)/),
           let red = Double(match.1), let green = Double(match.2), let blue = Double(match.3),
           let opacity = Double(match.4) {
            return ColorValue(red: red / 255, green: green / 255, blue: blue / 255, opacity: opacity)
        }
        throw TokenError.unreadable(token, text)
    }

    enum TokenError: Error {
        case missing(String)
        case unreadable(String, String)
    }
}
