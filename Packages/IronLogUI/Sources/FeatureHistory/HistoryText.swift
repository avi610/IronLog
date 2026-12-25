import DesignSystem
import Domain
import Foundation

enum HistoryText {
    static let unknownExercise = "Unknown exercise"

    static func sets(_ count: Int) -> String { count == 1 ? "1 set" : "\(count) sets" }

    /// "80 kg × 5", "+10 kg × 8", "8 reps, 20 kg assistance" or "1:30".
    static func performance(_ set: SetEntry, loadKind: LoadKind?, unit: WeightUnit) -> String {
        let weight = set.weight.flatMap { $0.kilograms == 0 && loadKind != .external ? nil : $0.label(in: unit) }
        let reps = set.reps.map { $0 == 1 ? "1 rep" : "\($0) reps" }
        let time = set.duration.flatMap { NumberEntry.duration($0).text }
        if loadKind == .assisted {
            return join([reps, time, weight.map { "\($0) assistance" }])
        }
        let load = weight.map { loadKind == .bodyweight ? "+\($0)" : $0 }
        if let load, let count = set.reps { return join(["\(load) × \(count)", time]) }
        return join([load, reps, time])
    }

    /// The same for VoiceOver, without symbols.
    static func spokenPerformance(_ set: SetEntry, loadKind: LoadKind?, unit: WeightUnit) -> String {
        let weight = set.weight.flatMap { weight -> String? in
            if weight.kilograms == 0, loadKind != .external { return nil }
            let text = NumberEntry.weight(weight, unit: unit, increment: 1).spokenText
            return switch loadKind {
            case .assisted: "\(text) assistance"
            case .bodyweight: "\(text) added"
            case .external, nil: text
            }
        }
        return join([
            weight, set.reps.map { NumberEntry.reps($0).spokenText },
            set.duration.map { NumberEntry.duration($0).spokenText },
        ])
    }

    static func rpe(_ value: Double) -> String {
        "RPE \(value.formatted(.number.precision(.fractionLength(0...1))))"
    }

    private static func join(_ parts: [String?]) -> String {
        let text = parts.compactMap(\.self).joined(separator: ", ")
        return text.isEmpty ? "–" : text
    }
}

/// How a set is numbered: warm-ups are counted apart from the rest. Kinds other than working show a letter.
struct SetLabel: Equatable {
    var short: String
    var spoken: String

    static func labels(for sets: [SetEntry]) -> [UUID: SetLabel] {
        var warmups = 0
        var others = 0
        var result: [UUID: SetLabel] = [:]
        for set in sets {
            if set.kind == .warmup {
                warmups += 1
                result[set.id] = SetLabel(short: "W", spoken: "Warm-up \(warmups)")
            } else {
                others += 1
                let short = switch set.kind {
                case .drop: "D"
                case .failure: "F"
                case .working, .warmup: "\(others)"
                }
                result[set.id] = SetLabel(short: short, spoken: "Set \(others)")
            }
        }
        return result
    }
}

extension SetKind {
    var title: String {
        switch self {
        case .warmup: "Warm-up"
        case .working: "Working set"
        case .drop: "Drop set"
        case .failure: "To failure"
        }
    }
}

/// Letters for the supersets in a workout, in the order they appear.
func supersetNames(in exercises: [WorkoutExercise]) -> [Int: String] {
    var result: [Int: String] = [:]
    for group in exercises.compactMap(\.supersetGroup) where result[group] == nil {
        let index = result.count
        // After Z come numbers. Nobody gets there, but old files can hold anything.
        let letter = index < 26 ? String(UnicodeScalar(UInt8(65 + index))) : "\(index + 1)"
        result[group] = "Superset \(letter)"
    }
    return result
}
