import DesignSystem
import Domain
import Foundation

/// What the next program session card says.
struct SessionCardContent: Equatable {
    /// Consecutive sets with the same target.
    struct SetGroup: Equatable {
        /// "Set 3" or "Sets 1–2"
        var label: String
        var count: Int
        /// "5", "5+" or "8–12". `nil` without a rep target.
        var reps: String?
        var spokenReps: String?
        /// "82.5 kg". `nil` when no weight has been set, such as for pull-ups.
        var weight: String?
        var spokenWeight: String?
    }

    struct Row: Equatable, Identifiable {
        let id: UUID
        var name: String
        var groups: [SetGroup]

        /// "5 × 5". `nil` when the sets differ, because then each group needs its own line.
        var summary: String? {
            guard groups.count == 1, let group = groups.first else { return nil }
            guard let reps = group.reps else { return group.count == 1 ? "1 set" : "\(group.count) sets" }
            return "\(group.count) × \(reps)"
        }

        var spokenText: String {
            let plan = groups.map { group in
                let sets = groups.count > 1 ? group.label : group.count == 1 ? "1 set" : "\(group.count) sets"
                let reps = group.spokenReps.map { groups.count > 1 ? ", \($0)" : " of \($0)" } ?? ""
                return sets + reps + (group.spokenWeight.map { ", \($0)" } ?? "")
            }
            return ([name] + plan).joined(separator: ". ")
        }
    }

    var title: String
    /// "5/3/1 · Cycle 1, week 2 of 4, day 3 of 4"
    var context: String
    var rows: [Row]

    init(session: PlannedSession, run: ProgramRun, names: (UUID) -> String, unit: WeightUnit) {
        title = session.name
        context = "\(run.definition.name) · \(Self.position(of: run))"
        rows = session.exercises.map { exercise in
            Row(id: exercise.id, name: names(exercise.exerciseID), groups: Self.groups(of: exercise.sets, unit: unit))
        }
    }

    /// Out-of-range positions count as the first, as in `ProgressionEngine`.
    private static func position(of run: ProgramRun) -> String {
        let days = max(1, run.definition.days.count)
        let day = "day \((0..<days).contains(run.dayIndex) ? run.dayIndex + 1 : 1) of \(days)"
        let weeks = run.definition.weeksPerCycle
        // With a one-week cycle the cycle number means little to the user, and 5×5's is not even a week long.
        guard weeks > 1 else { return day.prefix(1).uppercased() + day.dropFirst() }
        return "Cycle \(run.cycle + 1), week \((0..<weeks).contains(run.week) ? run.week + 1 : 1) of \(weeks), \(day)"
    }

    private static func groups(of sets: [SetEntry], unit: WeightUnit) -> [SetGroup] {
        var groups: [(target: SetTarget?, range: ClosedRange<Int>)] = []
        for (index, set) in sets.enumerated() {
            if let last = groups.last, last.target == set.target {
                groups[groups.count - 1].range = last.range.lowerBound...(index + 1)
            } else {
                groups.append((set.target, (index + 1)...(index + 1)))
            }
        }
        return groups.map { target, range in
            let reps = target?.reps
            let isOpen = target?.isAMRAP == true
            let weight = target?.weight.flatMap { $0.kilograms > 0 ? $0 : nil }
            return SetGroup(
                label: range.count == 1 ? "Set \(range.lowerBound)" : "Sets \(range.lowerBound)–\(range.upperBound)",
                count: range.count,
                reps: reps.map { isOpen ? "\($0.min)+" : $0.min == $0.max ? "\($0.min)" : "\($0.min)–\($0.max)" },
                spokenReps: reps.map { reps in
                    if isOpen { return "\(reps.min) or more reps" }
                    if reps.min != reps.max { return "\(reps.min) to \(reps.max) reps" }
                    return reps.min == 1 ? "1 rep" : "\(reps.min) reps"
                },
                weight: weight?.label(in: unit),
                spokenWeight: weight.map { NumberEntry.weight($0, unit: unit, increment: 1).spokenText })
        }
    }
}
