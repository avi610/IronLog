import Domain
import Foundation
import Testing
import TestSupport

@Test("One-rep max estimate covers 1 to 12 reps only")
func oneRepMax() {
    let weight = Weight(100, .kg)
    #expect(Statistics.estimatedOneRepMax(weight: weight, reps: 0) == nil)
    #expect(Statistics.estimatedOneRepMax(weight: weight, reps: 1) == weight)
    #expect(Statistics.estimatedOneRepMax(weight: weight, reps: 12)?.isApproximatelyEqual(to: Weight(140, .kg)) == true)
    #expect(Statistics.estimatedOneRepMax(weight: weight, reps: 13) == nil)
}

@Test("Volume ignores warm-ups and unchecked sets")
func volume() {
    let sets = [
        Fixtures.completedSet(40, x: 10, kind: .warmup),
        Fixtures.completedSet(80, x: 5),
        Fixtures.completedSet(80, x: 4, kind: .failure),
        SetEntry(weight: Weight(80, .kg), reps: 5),
    ]
    let performed = WorkoutExercise(exerciseID: Fixtures.bench.id, sets: sets)
    #expect(Statistics.volumeKilograms(of: performed, exercise: Fixtures.bench) == 720)

    var assisted = Fixtures.pullUp
    assisted.loadKind = .assisted
    #expect(Statistics.volumeKilograms(of: performed, exercise: assisted) == 0)
    #expect(Statistics.volumeKilograms(of: performed, exercise: Fixtures.plank) == 0)
}
