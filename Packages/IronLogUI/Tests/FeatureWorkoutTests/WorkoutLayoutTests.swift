import Domain
import Foundation
import TestSupport
import Testing

@testable import FeatureWorkout

struct WorkoutLayoutTests {
    private let catalog = Dictionary(uniqueKeysWithValues: Fixtures.exercises.map { ($0.id, $0) })

    /// Follows Next from the first field to the end, as (exercise, set, field).
    private func path(_ exercises: [WorkoutExercise]) -> [String] {
        var field = exercises.first?.sets.first.map { SetField(setID: $0.id, kind: .weight) }
        var result: [String] = []
        while let current = field, result.count < 50 {
            for (e, performed) in exercises.enumerated() {
                if let s = performed.sets.firstIndex(where: { $0.id == current.setID }) { result.append("\(e).\(s) \(current.kind)") }
            }
            field = WorkoutLayout.field(after: current, in: exercises, catalog: catalog)
        }
        return result
    }

    // MARK: Focus order

    @Test func nextMovesThroughTheRowThenToTheNextSetAndExercise() {
        #expect(path([performed(Fixtures.bench, sets: 2), performed(Fixtures.plank)]) == [
            "0.0 weight", "0.0 reps", "0.1 weight", "0.1 reps", "1.0 weight", "1.0 duration",
        ])
    }

    @Test func nextSkipsCheckedSetsButFinishesTheRowItIsIn() {
        var bench = performed(Fixtures.bench, sets: 3)
        bench.sets[0].completedAt = Fixtures.now
        bench.sets[1].completedAt = Fixtures.now
        #expect(path([bench]) == ["0.0 weight", "0.0 reps", "0.2 weight", "0.2 reps"])
    }

    @Test func nextAlternatesBetweenSupersetExercises() {
        let path = path([
            performed(Fixtures.bench, sets: 2, group: 1), performed(Fixtures.row, sets: 3, group: 1), performed(Fixtures.squat),
        ])
        #expect(path.filter { $0.hasSuffix("weight") } == [
            "0.0 weight", "1.0 weight", "0.1 weight", "1.1 weight", "1.2 weight", "2.0 weight",
        ])
    }

    @Test func supersetWarmUpsComeBeforeWorkingRounds() {
        var bench = performed(Fixtures.bench, sets: 2, group: 1)
        bench.sets[0].kind = .warmup
        let row = performed(Fixtures.row, sets: 1, group: 1)
        let order = WorkoutLayout.setOrder([bench, row]).map(\.set.id)
        #expect(order == [bench.sets[0].id, bench.sets[1].id, row.sets[0].id])
    }

    @Test func nothingFollowsTheLastFieldOrAnUnknownSet() {
        let bench = performed(Fixtures.bench)
        #expect(WorkoutLayout.field(after: SetField(setID: bench.sets[0].id, kind: .reps), in: [bench], catalog: catalog) == nil)
        #expect(WorkoutLayout.field(after: SetField(setID: UUID(), kind: .reps), in: [bench], catalog: catalog) == nil)
    }

    // MARK: Missing values

    @Test func missingFieldIsTheFirstEmptyOne() {
        let kg = Weight(80, .kg)
        #expect(WorkoutLayout.missingField(in: SetEntry(), exercise: Fixtures.bench) == .weight)
        #expect(WorkoutLayout.missingField(in: SetEntry(weight: kg), exercise: Fixtures.bench) == .reps)
        #expect(WorkoutLayout.missingField(in: SetEntry(weight: kg, reps: 0), exercise: Fixtures.bench) == .reps)
        #expect(WorkoutLayout.missingField(in: SetEntry(weight: kg, reps: 5), exercise: Fixtures.bench) == nil)
    }

    @Test func bodyweightNeedsNoWeightAndTimedExercisesNeedATime() {
        #expect(WorkoutLayout.missingField(in: SetEntry(), exercise: Fixtures.pullUp) == .reps)
        #expect(WorkoutLayout.missingField(in: SetEntry(reps: 5), exercise: Fixtures.pullUp) == nil)
        #expect(WorkoutLayout.missingField(in: SetEntry(reps: 5), exercise: Fixtures.plank) == .duration)
        #expect(WorkoutLayout.missingField(in: SetEntry(duration: 60), exercise: Fixtures.plank) == nil)
    }

    // MARK: Cards and moving

    @Test func neighboursInASupersetShareACard() {
        let blocks = WorkoutLayout.blocks([
            performed(Fixtures.squat), performed(Fixtures.bench, group: 7), performed(Fixtures.row, group: 7),
            performed(Fixtures.pullUp, group: 2), performed(Fixtures.plank, group: 2),
        ])
        #expect(blocks.map(\.supersetName) == [nil, "A", "B"])
        #expect(blocks.map(\.exercises.count) == [1, 2, 2])
    }

    @Test func aSeparatedSupersetKeepsItsName() {
        let blocks = WorkoutLayout.blocks([
            performed(Fixtures.bench, group: 1), performed(Fixtures.squat), performed(Fixtures.row, group: 1),
        ])
        #expect(blocks.map(\.supersetName) == ["A", nil, "A"])
    }

    @Test func movingNeverSplitsASuperset() throws {
        let exercises = [
            performed(Fixtures.squat), performed(Fixtures.bench, group: 1), performed(Fixtures.row, group: 1),
            performed(Fixtures.plank),
        ]
        func move(_ index: Int, _ direction: WorkoutLayout.Direction) -> [Int]? {
            WorkoutLayout.move(exercises[index].id, direction, in: exercises).map { Array($0.source) + [$0.destination] }
        }
        #expect(move(0, .up) == nil)
        #expect(move(0, .down) == [0, 3])
        #expect(move(1, .up) == [1, 2, 0])
        #expect(move(1, .down) == [1, 3])
        #expect(move(2, .up) == [2, 1])
        #expect(move(2, .down) == [1, 2, 4])
        #expect(move(3, .up) == [3, 1])
        #expect(move(3, .down) == nil)
    }
}
