import DesignSystem
import Domain
import Foundation

/// Words and numbers for set rows.
enum SetText {
    /// The set's number, not counting warm-ups, or the letter of its kind.
    static func marker(at index: Int, in sets: [SetEntry]) -> String {
        switch sets[index].kind {
        case .warmup: "W"
        case .drop: "D"
        case .failure: "F"
        case .working: "\(sets[...index].count { $0.kind != .warmup })"
        }
    }

    /// Starts VoiceOver labels, such as "Set 2" or "Set 3, drop set".
    static func spokenName(at index: Int, in sets: [SetEntry]) -> String {
        let number = sets[...index].count { ($0.kind == .warmup) == (sets[index].kind == .warmup) }
        return switch sets[index].kind {
        case .warmup: "Warm-up set \(number)"
        case .working: "Set \(number)"
        case .drop: "Set \(number), drop set"
        case .failure: "Set \(number), to failure"
        }
    }

    static func name(of kind: SetKind) -> String {
        switch kind {
        case .warmup: "Warm-up"
        case .working: "Working"
        case .drop: "Drop set"
        case .failure: "To failure"
        }
    }

    // MARK: Columns

    static func column(_ field: SetField.Kind, for exercise: Exercise?, unit: WeightUnit) -> String {
        switch field {
        case .weight:
            switch exercise?.loadKind {
            case .bodyweight: "+\(unit.rawValue)"
            case .assisted: "−\(unit.rawValue)"
            case .external, nil: unit.rawValue
            }
        case .reps: "Reps"
        case .duration: "Time"
        }
    }

    static func spokenColumn(_ field: SetField.Kind, for exercise: Exercise?) -> String {
        switch field {
        case .weight:
            switch exercise?.loadKind {
            case .bodyweight: "added weight"
            case .assisted: "assistance"
            case .external, nil: "weight"
            }
        case .reps: "reps"
        case .duration: "time"
        }
    }

    // MARK: Values

    static func entry(for field: SetField.Kind, in set: SetEntry, settings: AppSettings) -> NumberEntry {
        switch field {
        case .weight: .weight(set.weight, unit: settings.unit, increment: settings.weightIncrement)
        case .reps: .reps(set.reps)
        case .duration: .duration(set.duration)
        }
    }

    /// "80 × 6", "+10 × 8", "−20 × 8", "12 reps" or "1:30". `nil` when there is nothing to show.
    static func previous(_ set: SetEntry?, exercise: Exercise?, unit: WeightUnit) -> String? {
        guard let set else { return nil }
        let isTimed = exercise?.metric == .duration
        guard let amount = isTimed ? NumberEntry.duration(set.duration).text : set.reps.map(String.init) else { return nil }
        guard let weight = set.weight, weight.kilograms > 0 || exercise?.loadKind == .external else {
            return isTimed ? amount : amount == "1" ? "1 rep" : "\(amount) reps"
        }
        let sign = switch exercise?.loadKind {
        case .bodyweight: "+"
        case .assisted: "−"
        case .external, nil: ""
        }
        return "\(sign)\(weight.text(in: unit)) × \(amount)"
    }

    /// Targets the prefilled number cannot show: "5–8 reps" or "5+ reps".
    static func target(_ target: SetTarget?) -> String? {
        guard let target, let reps = target.reps else { return nil }
        if target.isAMRAP { return "\(reps.min)+ reps" }
        return reps.min < reps.max ? "\(reps.min)–\(reps.max) reps" : nil
    }

    static func rpe(_ value: Double) -> String { value.formatted(.number.precision(.fractionLength(0...1))) }

    /// "Off" or "2:30"
    static func rest(_ seconds: Int) -> String { seconds > 0 ? Clock.text(seconds) : "Off" }
}

enum Clock {
    /// "0:45", "12:05" or "1:02:05"
    static func text(_ seconds: Int) -> String {
        let seconds = max(0, seconds)
        let (hours, minutes) = (seconds / 3600, seconds / 60 % 60)
        let tail = padded(seconds % 60)
        return hours > 0 ? "\(hours):\(padded(minutes)):\(tail)" : "\(minutes):\(tail)"
    }

    static func spoken(_ seconds: Int) -> String {
        Duration.seconds(max(0, seconds)).formatted(.units(allowed: [.hours, .minutes, .seconds], width: .wide))
    }

    /// Whole seconds, rounded up so that a countdown reaches zero exactly when rest ends.
    static func secondsLeft(of rest: RestTimer, at date: Date) -> Int {
        // The small tolerance keeps a tick due exactly on the second from showing the second before.
        Int((rest.remaining(at: date) - 0.01).rounded(.up))
    }

    private static func padded(_ number: Int) -> String { number < 10 ? "0\(number)" : "\(number)" }
}
