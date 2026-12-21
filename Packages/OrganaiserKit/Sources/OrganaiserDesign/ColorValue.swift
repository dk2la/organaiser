/// A light or dark appearance. The apps follow the system appearance (ADR 0004).
public enum Appearance: Sendable, CaseIterable {
    case light, dark
}

/// The platform a value is for: some roles differ between the Mac and the iPhone.
public enum DesignPlatform: Sendable, CaseIterable {
    case mac, iPhone

    /// The platform this code runs on.
    public static var current: DesignPlatform {
        #if os(macOS)
        .mac
        #else
        .iPhone
        #endif
    }
}

/// A plain sRGB color, components 0...1.
public struct ColorValue: Hashable, Sendable {
    public var red: Double
    public var green: Double
    public var blue: Double
    public var opacity: Double

    public init(red: Double, green: Double, blue: Double, opacity: Double) {
        self.red = red
        self.green = green
        self.blue = blue
        self.opacity = opacity
    }

    /// An opaque color from a 0xRRGGBB number, as CSS writes it.
    static func rgb(_ hex: UInt32) -> ColorValue {
        ColorValue(
            red: Double((hex >> 16) & 0xff) / 255,
            green: Double((hex >> 8) & 0xff) / 255,
            blue: Double(hex & 0xff) / 255,
            opacity: 1
        )
    }

    /// A color from 0...255 components and an opacity, as CSS `rgba()` writes it.
    static func rgba(_ red: Double, _ green: Double, _ blue: Double, _ opacity: Double) -> ColorValue {
        ColorValue(red: red / 255, green: green / 255, blue: blue / 255, opacity: opacity)
    }
}

/// A role's value in the light and in the dark appearance.
public struct AppearanceColors: Hashable, Sendable {
    public var light: ColorValue
    public var dark: ColorValue

    public init(light: ColorValue, dark: ColorValue) {
        self.light = light
        self.dark = dark
    }

    public func value(in appearance: Appearance) -> ColorValue {
        switch appearance {
        case .light: light
        case .dark: dark
        }
    }
}
