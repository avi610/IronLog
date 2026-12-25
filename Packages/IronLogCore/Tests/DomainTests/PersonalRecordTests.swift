import Domain
import Foundation
import Testing
import TestSupport

@Suite("Personal records")
struct PersonalRecordTests {
    private static let assistedPullUp: Exercise = {
        var exercise = Fixtures.pullUp
        exercise.loadKind = .assisted
        return exercise
    }()

    private func session(_ sets: [SetEntry]) -> ExerciseSession {
        ExerciseSession(
            workoutID: UUID(), startedAt: Fixtures.daysAgo(7),
            performed: WorkoutExercise(exerciseID: UUID(), sets: sets))
    }

    /// The index of the set holding each record, which also checks that no kind repeats.
    private func records(
        _ sets: [SetEntry], after earlier: [[SetEntry]], exercise: Exercise = Fixtures.bench
    ) -> [PersonalRecord.Kind: Int] {
        let found = Statistics.records(
            in: WorkoutExercise(exerciseID: exercise.id, sets: sets), exercise: exercise,
            earlier: earlier.map(session))
        #expect(found.allSatisfy { $0.exerciseID == exercise.id })
        return Dictionary(uniqueKeysWithValues: found.map { record in
            (record.kind, sets.firstIndex { $0.id == record.setID } ?? -1)
        })
    }

    private func hold(_ seconds: TimeInterval) -> SetEntry {
        SetEntry(duration: seconds, completedAt: Fixtures.now)
    }

    private func bodyweight(x reps: Int) -> SetEntry {
        SetEntry(reps: reps, completedAt: Fixtures.now)
    }

    @Test("The first session is a baseline")
    func firstSession() {
        let sets = [Fixtures.completedSet(100, x: 5)]
        #expect(records(sets, after: []).isEmpty)
        #expect(records([hold(60)], after: [], exercise: Fixtures.plank).isEmpty)
        // Earlier sessions with nothing eligible are no baseline either.
        let unchecked = SetEntry(weight: Weight(50, .kg), reps: 5)
        #expect(records(sets, after: [[unchecked, Fixtures.completedSet(40, x: 5, kind: .warmup)]]).isEmpty)
    }

    @Test("Heavier for fewer reps is a weight record only")
    func heaviest() {
        // 105 × 1 is worth 105; the earlier 100 × 5 is worth 116.7.
        #expect(records([Fixtures.completedSet(105, x: 1)], after: [[Fixtures.completedSet(100, x: 5)]]) == [.heaviestWeight: 0])
    }

    @Test("A lighter set can still have the best estimated max")
    func oneRepMax() {
        // 90 × 10 is worth 120; 100 × 5 is worth 116.7.
        #expect(records([Fixtures.completedSet(90, x: 10)], after: [[Fixtures.completedSet(100, x: 5)]]) == [.estimatedOneRepMax: 0])
    }

    @Test("An estimated max needs an earlier estimate to beat")
    func oneRepMaxWithoutBaseline() {
        #expect(records([Fixtures.completedSet(80, x: 5)], after: [[Fixtures.completedSet(80, x: 15)]]).isEmpty)
    }

    @Test("More reps at a known weight, above the range of the estimate")
    func repsAtWeight() {
        let earlier = [[Fixtures.completedSet(60, x: 15), Fixtures.completedSet(100, x: 5)]]
        #expect(records([Fixtures.completedSet(60, x: 16)], after: earlier) == [.mostRepsAtWeight: 0])
        // 62.5 was never lifted before, so there is nothing to compare its reps with.
        #expect(records([Fixtures.completedSet(62.5, x: 16)], after: earlier).isEmpty)
    }

    @Test("Equalling a best is not a record, and neither is a rounding difference")
    func ties() {
        let earlier = [[Fixtures.completedSet(100, x: 5)]]
        #expect(records([Fixtures.completedSet(100, x: 5)], after: earlier).isEmpty)
        #expect(records([Fixtures.completedSet(100.005, x: 5)], after: earlier).isEmpty)
        #expect(records([hold(60)], after: [[hold(60)]], exercise: Fixtures.plank).isEmpty)
    }

    @Test("The best set gets the record, the earliest one if tied")
    func bestSet() {
        let sets = [
            Fixtures.completedSet(102.5, x: 5), Fixtures.completedSet(105, x: 5), Fixtures.completedSet(105, x: 5),
        ]
        #expect(records(sets, after: [[Fixtures.completedSet(100, x: 5)]]) == [.heaviestWeight: 1, .estimatedOneRepMax: 1])
    }

    @Test("Rep records at several weights give one record: most reps, then the heavier weight")
    func severalRepRecords() {
        let earlier = [[Fixtures.completedSet(100, x: 3), Fixtures.completedSet(80, x: 5), Fixtures.completedSet(120, x: 5)]]
        #expect(records([Fixtures.completedSet(100, x: 4), Fixtures.completedSet(80, x: 6)], after: earlier) == [.mostRepsAtWeight: 1])
        #expect(records([Fixtures.completedSet(80, x: 6), Fixtures.completedSet(100, x: 6)], after: earlier) == [.mostRepsAtWeight: 1])
        #expect(records([Fixtures.completedSet(80, x: 6), Fixtures.completedSet(80, x: 6)], after: earlier) == [.mostRepsAtWeight: 0])
    }

    @Test("Compares with the best of all earlier sessions, not the last one")
    func allSessions() {
        let earlier = [[Fixtures.completedSet(90, x: 5)], [Fixtures.completedSet(110, x: 5)]]
        #expect(records([Fixtures.completedSet(100, x: 5)], after: earlier).isEmpty)
    }

    @Test("Warm-up, unchecked and zero-rep sets never hold a record")
    func ineligible() {
        let sets = [
            Fixtures.completedSet(150, x: 5, kind: .warmup),
            SetEntry(weight: Weight(150, .kg), reps: 5),
            Fixtures.completedSet(150, x: 0),
        ]
        #expect(records(sets, after: [[Fixtures.completedSet(100, x: 5)]]).isEmpty)
    }

    @Test("Bodyweight: most reps at the same added weight, where none means zero")
    func bodyweightReps() {
        let earlier = [[bodyweight(x: 10), Fixtures.completedSet(10, x: 5)]]
        #expect(records([bodyweight(x: 11)], after: earlier, exercise: Fixtures.pullUp) == [.mostRepsAtWeight: 0])
        #expect(records([Fixtures.completedSet(0, x: 11)], after: earlier, exercise: Fixtures.pullUp) == [.mostRepsAtWeight: 0])
        #expect(records([Fixtures.completedSet(10, x: 6)], after: earlier, exercise: Fixtures.pullUp) == [.mostRepsAtWeight: 0])
        // More added weight than ever is not one of the bodyweight records.
        #expect(records([Fixtures.completedSet(20, x: 3)], after: earlier, exercise: Fixtures.pullUp).isEmpty)
    }

    @Test("Assisted: least help, the set with more reps if tied")
    func leastAssistance() {
        let earlier = [[Fixtures.completedSet(30, x: 8)]]
        let sets = [Fixtures.completedSet(25, x: 4), Fixtures.completedSet(25, x: 6), Fixtures.completedSet(25, x: 6)]
        #expect(records(sets, after: earlier, exercise: Self.assistedPullUp) == [.leastAssistance: 1])
        #expect(records([Fixtures.completedSet(35, x: 8)], after: earlier, exercise: Self.assistedPullUp).isEmpty)
        // An empty weight is missing data, not zero help.
        #expect(records([bodyweight(x: 8)], after: earlier, exercise: Self.assistedPullUp).isEmpty)
    }

    @Test("Assisted: most reps with the same help")
    func assistedReps() {
        #expect(records([Fixtures.completedSet(30, x: 9)], after: [[Fixtures.completedSet(30, x: 8)]], exercise: Self.assistedPullUp) == [.mostRepsAtWeight: 0])
    }

    @Test("Timed exercises: longest hold, the earliest if tied")
    func duration() {
        #expect(records([hold(50), hold(75), hold(75)], after: [[hold(60)]], exercise: Fixtures.plank) == [.longestDuration: 1])
    }
}
