import Foundation

public enum Statistics {
    /// Checked sets that are not warm-ups. Every statistic uses only these.
    public static func eligibleSets(in sets: [SetEntry]) -> [SetEntry] {
        sets.filter { $0.isCompleted && $0.kind != .warmup }
    }

    /// Epley estimate for 1 to 12 reps; outside that range it is too unreliable to show.
    public static func estimatedOneRepMax(weight: Weight, reps: Int) -> Weight? {
        switch reps {
        case 1: weight
        case 2...12: Weight(kilograms: weight.kilograms * (1 + Double(reps) / 30))
        default: nil
        }
    }

    /// Bodyweight exercises count added weight only. Assisted and timed exercises count as zero.
    public static func volumeKilograms(of performed: WorkoutExercise, exercise: Exercise) -> Double {
        guard exercise.metric == .reps, exercise.loadKind != .assisted else { return 0 }
        return eligibleSets(in: performed.sets).reduce(0) { total, set in
            total + (set.weight?.kilograms ?? 0) * Double(set.reps ?? 0)
        }
    }
}
