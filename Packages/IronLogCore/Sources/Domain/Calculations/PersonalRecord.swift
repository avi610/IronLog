import Foundation

public struct PersonalRecord: Sendable, Hashable {
    public enum Kind: String, Sendable, CaseIterable {
        case heaviestWeight, estimatedOneRepMax, mostRepsAtWeight, leastAssistance, longestDuration
    }

    public var exerciseID: UUID
    public var setID: UUID
    public var kind: Kind

    public init(exerciseID: UUID, setID: UUID, kind: Kind) {
        self.exerciseID = exerciseID
        self.setID = setID
        self.kind = kind
    }
}

extension Statistics {
    /// Records set by `performed` against `earlier` sessions, by the rules in docs/specs/domain.md.
    /// Returns none when there are no earlier sessions: the first one is the baseline.
    ///
    /// The caller chooses `earlier`: sessions of the same exercise that started before this one.
    /// Each kind appears at most once. Sets without the numbers a kind needs are ignored.
    public static func records(
        in performed: WorkoutExercise, exercise: Exercise, earlier: [ExerciseSession]
    ) -> [PersonalRecord] {
        let current = eligibleSets(in: performed.sets)
        let past = earlier.flatMap { eligibleSets(in: $0.performed.sets) }

        func record(_ kind: PersonalRecord.Kind, _ set: SetEntry?) -> PersonalRecord? {
            set.map { PersonalRecord(exerciseID: exercise.id, setID: $0.id, kind: kind) }
        }

        if exercise.metric == .duration {
            let longest = bestSet(in: current, past: past) { set in set.duration.flatMap { $0 > 0 ? $0 : nil } }
            return [record(.longestDuration, longest)].compactMap { $0 }
        }

        let lifts = current.compactMap { Lift($0, loadKind: exercise.loadKind) }
        let pastLifts = past.compactMap { Lift($0, loadKind: exercise.loadKind) }
        let mostReps = record(.mostRepsAtWeight, mostRepsLift(in: lifts, past: pastLifts, loadKind: exercise.loadKind)?.set)

        switch exercise.loadKind {
        case .external:
            let heaviest = bestSet(in: lifts, past: pastLifts) { $0.weight.kilograms }
            let oneRepMax = bestSet(in: lifts, past: pastLifts) {
                estimatedOneRepMax(weight: $0.weight, reps: $0.reps)?.kilograms
            }
            return [
                record(.heaviestWeight, heaviest?.set), record(.estimatedOneRepMax, oneRepMax?.set), mostReps,
            ].compactMap { $0 }
        case .bodyweight:
            return [mostReps].compactMap { $0 }
        case .assisted:
            // Less help is better, so compare negated weights. Equal help goes to the set with more reps.
            let byReps = lifts.enumerated()
                .sorted { ($1.element.reps, $0.offset) < ($0.element.reps, $1.offset) }
                .map(\.element)
            let least = bestSet(in: byReps, past: pastLifts) { -$0.weight.kilograms }
            return [record(.leastAssistance, least?.set), mostReps].compactMap { $0 }
        }
    }

    /// A set with at least one rep and a known weight.
    private struct Lift {
        var set: SetEntry
        var weight: Weight
        var reps: Int

        init?(_ set: SetEntry, loadKind: LoadKind) {
            guard let reps = set.reps, reps > 0 else { return nil }
            // Only bodyweight exercises give a missing weight a meaning: nothing added.
            guard let weight = set.weight ?? (loadKind == .bodyweight ? Weight(kilograms: 0) : nil) else { return nil }
            self.set = set
            self.weight = weight
            self.reps = reps
        }
    }

    /// The highest-valued set, if it beats every past value. The first wins a tie.
    private static func bestSet<Element>(
        in current: [Element], past: [Element], value: (Element) -> Double?
    ) -> Element? {
        guard let previousBest = past.compactMap(value).max() else { return nil }
        var best: (element: Element, value: Double)?
        for element in current {
            guard let candidate = value(element), candidate > previousBest + Weight.tolerance else { continue }
            if let best, candidate <= best.value + Weight.tolerance { continue }
            best = (element, candidate)
        }
        return best?.element
    }

    /// Several weights can each have a rep record. The most reps wins, then the harder weight, then the earliest.
    private static func mostRepsLift(in current: [Lift], past: [Lift], loadKind: LoadKind) -> Lift? {
        var best: Lift?
        for lift in current {
            let previous = past.filter { $0.weight.isApproximatelyEqual(to: lift.weight) }.map(\.reps).max()
            guard let previous, lift.reps > previous else { continue }
            if let best {
                let sameWeight = lift.weight.isApproximatelyEqual(to: best.weight)
                let isHarder = !sameWeight && (loadKind == .assisted ? lift.weight < best.weight : lift.weight > best.weight)
                guard lift.reps > best.reps || (lift.reps == best.reps && isHarder) else { continue }
            }
            best = lift
        }
        return best
    }
}
