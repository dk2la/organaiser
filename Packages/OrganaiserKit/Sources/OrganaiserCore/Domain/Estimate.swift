/// The values a Project can estimate its Tasks with. The raw values are stored: never change them.
public enum EstimateScale: String, Hashable, Codable, Sendable, CaseIterable, ArgumentSchemaProviding {
    case exponential
    case fibonacci
    case linear
    /// Sizes that count as the numbers of `fibonacci`.
    case tShirt

    /// The name shown to the user.
    public var name: String {
        switch self {
        case .exponential: "Exponential"
        case .fibonacci: "Fibonacci"
        case .linear: "Linear"
        case .tShirt: "T-shirt sizes"
        }
    }

    /// How many values the scale has without its extension.
    private static let usualCount = 5
    static let sizes = ["XS", "S", "M", "L", "XL", "XXL", "XXXL"]

    /// The points of the values, smallest first.
    func points(isExtended: Bool) -> [Int] {
        let all = switch self {
        case .exponential: [1, 2, 4, 8, 16, 32, 64]
        case .fibonacci, .tShirt: [1, 2, 3, 5, 8, 13, 21]
        case .linear: [1, 2, 3, 4, 5, 6, 7]
        }
        return isExtended ? all : Array(all.prefix(Self.usualCount))
    }

    /// What the scale calls these points; points it does not have are their own name.
    func name(of points: Int) -> String {
        guard self == .tShirt, let index = self.points(isExtended: true).firstIndex(of: points) else {
            return String(points)
        }
        return Self.sizes[index]
    }

    /// The points of a T-shirt size, in any case.
    static func points(ofSize size: String) -> Int? {
        sizes.firstIndex(of: size.uppercased()).map { EstimateScale.tShirt.points(isExtended: true)[$0] }
    }
}

/// A value of an Estimate: the points it counts as, and what the Project's scale calls it.
public struct EstimateValue: Hashable, Codable, Sendable, Identifiable {
    public var points: Int
    /// "3", or "M" for T-shirt sizes.
    public var name: String

    public var id: Int { points }
}

/// How a Project that uses estimates counts them. There are none for a Project without estimates, nor for Tasks without
/// a Project: then nothing about estimates is shown.
public struct EstimateSettings: Hashable, Codable, Sendable {
    /// Can be one that only a later version knows: its values show as numbers, and none can be chosen here.
    public var scale: Choice<EstimateScale>
    public var isExtended: Bool
    public var allowsZero: Bool
    /// Whether a Task without an estimate counts as 1 in sums; otherwise it does not count.
    public var countsUnestimated: Bool

    /// The values to choose from, smallest first.
    public var values: [EstimateValue] {
        guard let points = scale.known?.points(isExtended: isExtended) else { return [] }
        return ((allowsZero ? [0] : []) + points).map(value(of:))
    }

    /// These points as the scale names them. A Task can have points the scale does not offer, from before the settings
    /// changed or from another Project.
    public func value(of points: Int) -> EstimateValue {
        EstimateValue(points: points, name: scale.known?.name(of: points) ?? String(points))
    }
}

extension Project {
    /// How the Project estimates its Tasks; nil while it does not.
    public var estimateSettings: EstimateSettings? {
        guard usesEstimates else { return nil }
        return EstimateSettings(
            scale: estimateScale, isExtended: extendsEstimates, allowsZero: allowsZeroEstimates,
            countsUnestimated: countsUnestimated)
    }
}
