import Domain
import Foundation

extension Weight {
    /// "82.5", without a unit.
    public func text(in unit: WeightUnit) -> String {
        value(in: unit).formatted(.number.precision(.fractionLength(0...2)).grouping(.never))
    }

    /// "82.5 kg"
    public func label(in unit: WeightUnit) -> String { "\(text(in: unit)) \(unit.rawValue)" }
}

public enum Format {
    /// "2,430 kg"
    public static func volume(_ kilograms: Double, in unit: WeightUnit) -> String {
        let value = Weight(kilograms: kilograms).value(in: unit)
        return "\(value.formatted(.number.precision(.fractionLength(0)))) \(unit.rawValue)"
    }

    /// "58 min" or "1 h 12 min"
    public static func duration(from start: Date, to end: Date) -> String {
        let minutes = max(0, Int(end.timeIntervalSince(start) / 60))
        return minutes < 60 ? "\(minutes) min" : "\(minutes / 60) h \(minutes % 60) min"
    }
}
