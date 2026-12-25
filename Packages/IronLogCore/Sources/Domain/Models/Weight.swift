/// A weight, always stored in kilograms. Convert only when showing or reading user input.
public struct Weight: Codable, Sendable, Hashable, Comparable {
    public static let kilogramsPerPound = 0.45359237
    /// Weights closer than this count as equal, which absorbs unit-conversion error.
    public static let tolerance = 0.01

    public var kilograms: Double

    public init(kilograms: Double) {
        self.kilograms = kilograms
    }

    public init(_ value: Double, _ unit: WeightUnit) {
        kilograms = unit == .kg ? value : value * Self.kilogramsPerPound
    }

    public func value(in unit: WeightUnit) -> Double {
        unit == .kg ? kilograms : kilograms / Self.kilogramsPerPound
    }

    /// Rounds to the nearest multiple of `increment`, measured in `unit`.
    public func rounded(toNearest increment: Double, in unit: WeightUnit) -> Weight {
        guard increment > 0 else { return self }
        return Weight((value(in: unit) / increment).rounded() * increment, unit)
    }

    public func isApproximatelyEqual(to other: Weight) -> Bool {
        abs(kilograms - other.kilograms) < Self.tolerance
    }

    public static func < (lhs: Weight, rhs: Weight) -> Bool {
        lhs.kilograms < rhs.kilograms
    }
}
