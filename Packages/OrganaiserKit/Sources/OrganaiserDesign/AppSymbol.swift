import SwiftUI

/// The icons of the redesign prototype: thin outlines on a grid of 16 points, its `P` table word for word.
public enum AppSymbol: String, CaseIterable, Sendable {
    case note = "M4 2.5h8v11H4zM6 5.5h4M6 8h4"
    case calendar = "M2.5 3.5h11v10h-11zM2.5 6.5h11M5.5 2v2.5M10.5 2v2.5"
    case task = """
        M8 2.2a5.8 5.8 0 1 0 0 11.6a5.8 5.8 0 1 0 0-11.6M5.5 8l1.8 1.8L10.7 6.3
        """
    case folder = "M2 4.5h4l1.5 1.5H14v7H2z"
    case plus = "M8 3v10M3 8h10"
    case microphone = "M8 2a2 2 0 0 1 2 2v3.5a2 2 0 0 1-4 0V4a2 2 0 0 1 2-2M4 7.5a4 4 0 0 0 8 0M8 11.5V14"
    case trash = "M3 4.5h10M6 4.5V3h4v1.5M4.5 4.5l.5 9h6l.5-9"
    case search = "M7 2.5a4.5 4.5 0 1 0 0 9a4.5 4.5 0 1 0 0-9M10.3 10.3L13.5 13.5"
    case bolt = "M9 1.5L3.5 9H8l-1 5.5L12.5 7H8z"
    case spark = "M8 2l1.5 4.5L14 8l-4.5 1.5L8 14l-1.5-4.5L2 8l4.5-1.5z"

    private static let systemImages: [String: AppSymbol] = [
        "note.text": .note, "square.and.pencil": .note, "calendar": .calendar, "calendar.badge.plus": .calendar,
        "checklist": .task, "folder": .folder, "plus": .plus, "mic": .microphone, "mic.fill": .microphone,
        "waveform": .microphone, "trash": .trash, "magnifyingglass": .search, "bolt": .bolt, "sparkles": .spark
    ]

    /// The prototype's icon for what the app names with an SF Symbol, if it has one.
    public init?(systemImage: String) {
        guard let symbol = Self.systemImages[systemImage] else { return nil }
        self = symbol
    }

    /// The outline in the 16 points of the prototype's view box.
    public var path: Path { SVGPath.path(rawValue) }
}

/// An icon 16 points wide: the prototype's where it has one, else the SF Symbol in the same weight. It takes the
/// foreground style around it.
public struct AppIcon: View {
    private let symbol: AppSymbol?
    private let systemImage: String
    @ScaledMetric(relativeTo: .body) private var size: CGFloat = 16

    public init(_ systemImage: String) {
        symbol = AppSymbol(systemImage: systemImage)
        self.systemImage = systemImage
    }

    public init(_ symbol: AppSymbol) {
        self.symbol = symbol
        systemImage = ""
    }

    public var body: some View {
        Group {
            if let symbol {
                Outline(symbol: symbol)
                    .stroke(style: StrokeStyle(lineWidth: 1.5 * size / 16, lineCap: .round, lineJoin: .round))
            } else {
                Image(systemName: systemImage).font(.system(size: size * 0.82))
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }

    private struct Outline: Shape {
        let symbol: AppSymbol

        func path(in rect: CGRect) -> Path {
            symbol.path.applying(CGAffineTransform(scaleX: rect.width / 16, y: rect.height / 16))
        }
    }
}

/// Reads the path data of an SVG `d` attribute: the commands the icons above use, with round arcs only.
struct SVGPath {
    private var path = Path()
    private var numbers: [CGFloat] = []
    private var number = ""
    private var command: Character = "M"
    private var point = CGPoint.zero
    private var start = CGPoint.zero

    static func path(_ data: String) -> Path {
        var reader = SVGPath()
        data.forEach { reader.read($0) }
        reader.finishCommand()
        return reader.path
    }

    private mutating func read(_ character: Character) {
        switch character {
        case _ where character.isLetter:
            finishCommand()
            command = character
            guard character.lowercased() == "z" else { return }
            path.closeSubpath()
            point = start
        case _ where character.isNumber:
            number.append(character)
        case "-":
            finishNumber()
            number = "-"
        case ".":
            if number.contains(".") { finishNumber() }
            number.append(character)
        default:
            finishNumber()
        }
    }

    private mutating func finishNumber() {
        if let value = Double(number) { numbers.append(value) }
        number = ""
    }

    private mutating func finishCommand() {
        finishNumber()
        let size = switch command.lowercased() {
        case "m", "l": 2
        case "a": 7
        default: 1
        }
        for index in stride(from: 0, to: numbers.count - size + 1, by: size) {
            draw(Array(numbers[index..<(index + size)]), isFirst: index == 0)
        }
        numbers = []
    }

    private mutating func draw(_ values: [CGFloat], isFirst: Bool) {
        let origin = command.isLowercase ? point : .zero
        switch command.lowercased() {
        case "m" where isFirst:
            point = CGPoint(x: origin.x + values[0], y: origin.y + values[1])
            path.move(to: point)
            start = point
        case "m", "l":
            line(to: CGPoint(x: origin.x + values[0], y: origin.y + values[1]))
        case "h":
            line(to: CGPoint(x: origin.x + values[0], y: point.y))
        case "v":
            line(to: CGPoint(x: point.x, y: origin.y + values[0]))
        case "a":
            let end = CGPoint(x: origin.x + values[5], y: origin.y + values[6])
            arc(to: end, radius: values[0], isLarge: values[3] == 1, isClockwise: values[4] == 1)
        default: break
        }
    }

    private mutating func line(to end: CGPoint) {
        path.addLine(to: end)
        point = end
    }

    /// The arc of a circle to a point (SVG 1.1, F.6.5). `isClockwise` is as seen on the screen.
    private mutating func arc(to end: CGPoint, radius: CGFloat, isLarge: Bool, isClockwise: Bool) {
        let half = CGSize(width: (end.x - point.x) / 2, height: (end.y - point.y) / 2)
        let distance = hypot(half.width, half.height)
        guard distance > 0 else { return }
        let radius = max(radius, distance)
        let height = (radius * radius - distance * distance).squareRoot() * (isLarge == isClockwise ? -1 : 1)
        let center = CGPoint(
            x: point.x + half.width - height * half.height / distance,
            y: point.y + half.height + height * half.width / distance)
        path.addArc(
            center: center, radius: radius,
            startAngle: .radians(atan2(point.y - center.y, point.x - center.x)),
            endAngle: .radians(atan2(end.y - center.y, end.x - center.x)), clockwise: !isClockwise)
        point = end
    }
}
