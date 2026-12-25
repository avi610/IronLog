import Domain
import Foundation
import TestSupport
import Testing
@testable import FeatureRoutines

struct RoutineDraftTests {
    private func groups(_ draft: RoutineDraft) -> [Int?] { draft.exercises.map(\.supersetGroup) }

    private func built(_ draft: RoutineDraft, metric: SetMetric? = .reps) -> Routine {
        draft.routine(updatedAt: Fixtures.now) { _ in metric }
    }

    @Test func openingAndSavingChangesNothing() {
        let original = routine(groups: [1, 1, nil])
        #expect(built(RoutineDraft(original)) == original)
    }

    @Test func keepsOpenEndedTargets() {
        var original = routine()
        original.exercises[0].sets[1].target.isAMRAP = true
        #expect(built(RoutineDraft(original)) == original)
    }

    @Test func addingASetCopiesTheLastWithANewID() {
        var draft = RoutineDraft(routine())
        let id = draft.exercises[0].id
        draft.addSet(to: id)
        let sets = built(draft).exercises[0].sets
        #expect(sets.count == 3)
        #expect(sets[2].target == sets[1].target)
        #expect(sets[2].kind == sets[1].kind)
        #expect(Set(sets.map(\.id)).count == 3)
    }

    @Test func addingASetToAnExerciseWithoutSetsStartsBlank() {
        var draft = RoutineDraft(sortIndex: 0)
        draft.add(exerciseIDs: [Fixtures.bench.id], restSeconds: 120)
        let id = draft.exercises[0].id
        draft.remove(set: draft.exercises[0].sets[0].id, from: id)
        #expect(draft.exercises[0].sets.isEmpty)
        draft.addSet(to: id)
        #expect(built(draft).exercises[0].sets.map(\.target) == [SetTarget()])
    }

    @Test func addedExercisesKeepTheirOrderAndMayRepeat() {
        var draft = RoutineDraft(sortIndex: 0)
        draft.add(exerciseIDs: [Fixtures.row.id, Fixtures.bench.id, Fixtures.row.id], restSeconds: 75)
        #expect(draft.exercises.map(\.exerciseID) == [Fixtures.row.id, Fixtures.bench.id, Fixtures.row.id])
        #expect(Set(draft.exercises.map(\.id)).count == 3)
        #expect(draft.exercises.allSatisfy { $0.restSeconds == 75 })
    }

    @Test(arguments: [
        (5, nil, RepRange(5)), (5, 8, RepRange(5, 8)), (12, 8, RepRange(8, 12)), (nil, 8, RepRange(8)),
        (0, nil, nil), (nil, nil, nil),
    ] as [(Int?, Int?, RepRange?)])
    func repLimits(min: Int?, max: Int?, expected: RepRange?) {
        let set = RoutineDraft.Set(id: UUID(), minReps: min, maxReps: max)
        #expect(set.template(metric: .reps).target.reps == expected)
    }

    @Test func storesOnlyWhatTheExerciseIsMeasuredIn() {
        let set = RoutineDraft.Set(id: UUID(), weight: Weight(10, .kg), minReps: 5, duration: 45, isAMRAP: true)
        #expect(set.template(metric: .duration).target == SetTarget(weight: Weight(10, .kg), duration: 45))
        #expect(set.template(metric: .reps).target == SetTarget(reps: RepRange(5), weight: Weight(10, .kg), isAMRAP: true))
    }

    @Test func needsANameAndAnExercise() {
        var draft = RoutineDraft(sortIndex: 0)
        #expect(draft.problem == .noName)
        draft.name = " \n"
        #expect(draft.problem == .noName)
        draft.name = " Legs "
        #expect(draft.problem == .noExercises)
        draft.add(exerciseIDs: [Fixtures.squat.id], restSeconds: 120)
        #expect(draft.problem == nil)
        #expect(built(draft).name == "Legs")
    }

    @Test func setLabelsSkipWarmups() {
        let kinds: [SetKind] = [.warmup, .working, .drop, .working, .failure]
        let sets = kinds.map { RoutineDraft.Set(id: UUID(), kind: $0) }
        #expect(sets.indices.map(sets.label) == ["W", "1", "D", "3", "F"])
    }

    // MARK: Supersets

    @Test func supersetWithNextGrowsAndMergesGroups() {
        var draft = RoutineDraft(routine(groups: [nil, nil, nil, 4, 4]))
        draft.supersetWithNext(draft.exercises[0].id)
        #expect(groups(draft) == [5, 5, nil, 4, 4])
        draft.supersetWithNext(draft.exercises[1].id)
        #expect(groups(draft) == [5, 5, 5, 4, 4])
        #expect(draft.exercises.map(draft.supersetName) == ["Superset A", "Superset A", "Superset A", "Superset B", "Superset B"])
        draft.supersetWithNext(draft.exercises[2].id)
        #expect(groups(draft) == [5, 5, 5, 5, 5])
        draft.supersetWithNext(draft.exercises[4].id)
        #expect(groups(draft) == [5, 5, 5, 5, 5])
    }

    @Test func leavingAPairEndsIt() {
        var draft = RoutineDraft(routine(groups: [1, 1]))
        draft.leaveSuperset(draft.exercises[0].id)
        #expect(groups(draft) == [nil, nil])
    }

    @Test func leavingFromTheMiddleMovesBelowTheRest() {
        var draft = RoutineDraft(routine(groups: [1, 1, 1, nil]))
        let ids = draft.exercises.map(\.id)
        draft.leaveSuperset(ids[1])
        #expect(draft.exercises.map(\.id) == [ids[0], ids[2], ids[1], ids[3]])
        #expect(groups(draft) == [1, 1, nil, nil])
    }

    @Test func removingAnExerciseEndsItsPair() {
        var draft = RoutineDraft(routine(groups: [1, 1, nil]))
        draft.remove(exercise: draft.exercises[1].id)
        #expect(groups(draft) == [nil, nil])
    }

    @Test(arguments: [
        // Dropped inside a superset: joins it.
        ([1, 1, nil], 2, 1, [1, 1, 1]),
        // Moved out of a pair: both leave.
        ([1, 1, nil], 1, 3, [nil, nil, nil]),
        // Moved out of three: two remain.
        ([1, 1, 1, nil], 0, 4, [1, 1, nil, nil]),
        // Moved within: stays.
        ([1, 1, 1], 0, 3, [1, 1, 1]),
        // From one superset into another.
        ([1, 1, 2, 2], 0, 3, [nil, 2, 2, 2]),
        // Next to a superset, not inside.
        ([nil, 1, 1], 0, 3, [1, 1, nil]),
    ] as [([Int?], Int, Int, [Int?])])
    func moving(before: [Int?], from: Int, to: Int, after: [Int?]) {
        var draft = RoutineDraft(routine(groups: before))
        let moved = draft.exercises[from].id
        draft.move(fromOffsets: [from], toOffset: to)
        #expect(groups(draft) == after)
        #expect(draft.exercises[to > from ? to - 1 : to].id == moved)
    }
}
