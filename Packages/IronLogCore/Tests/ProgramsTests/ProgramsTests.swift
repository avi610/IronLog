import Domain
import Foundation
import Programs
import Testing
import TestSupport

let kg = AppSettings.defaults(for: .kg)

/// The planned workout with every set checked, after `edit` changes it.
func perform(
    _ plan: PlannedSession, edit: (inout WorkoutExercise) -> Void = { _ in }
) -> Workout {
    var workout = Fixtures.workout(plan.name, daysAgo: 1, exercises: plan.exercises)
    workout.programRunID = plan.programRunID
    for index in workout.exercises.indices {
        for set in workout.exercises[index].sets.indices {
            workout.exercises[index].sets[set].completedAt = Fixtures.now
        }
        edit(&workout.exercises[index])
    }
    return workout
}

func setReps(_ reps: [Int], _ exercise: inout WorkoutExercise) {
    for (index, count) in reps.enumerated() { exercise.sets[index].reps = count }
}

func isClose(_ weight: Weight?, _ kilograms: Double) -> Bool {
    weight?.isApproximatelyEqual(to: Weight(kilograms: kilograms)) == true
}

/// A one-slot program, for testing one rule at a time.
struct OneSlot {
    static let slotID = UUID()
    var run: ProgramRun

    init(_ rule: ProgressionRule, kilograms: Double, weeks: Int = 1, failures: Int = 0) {
        let slot = ProgramSlot(id: Self.slotID, exerciseID: Fixtures.bench.id, rule: rule, restSeconds: 200)
        run = ProgramRun(
            definition: ProgramDefinition(
                id: UUID(), name: "Test", summary: "", weeksPerCycle: weeks,
                days: [ProgramDay(id: UUID(), name: "Only Day", slots: [slot])]),
            startedAt: Fixtures.now,
            slotStates: [SlotState(
                slotID: Self.slotID, weight: Weight(kilograms: kilograms), consecutiveFailures: failures)])
    }

    static let linear = ProgressionRule.linear(
        sets: 3, reps: 5, incrementKg: 2.5, failuresBeforeDeload: 3, deloadFactor: 0.9)
    static let double = ProgressionRule.doubleProgression(sets: 3, reps: RepRange(8, 12), incrementKg: 2.5)
    static let percentage = ProgressionRule.percentage(
        weeks: [[PercentSet(0.5, reps: 5)], [PercentSet(0.6, reps: 3, isAMRAP: true)]], cycleIncrementKg: 5)

    var weight: Double { run.slotStates[0].weight.kilograms }
    var failures: Int { run.slotStates[0].consecutiveFailures }

    @discardableResult
    mutating func session(_ edit: (inout WorkoutExercise) -> Void = { _ in }) -> [ProgressionChange] {
        let result = ProgressionEngine.advance(run, with: perform(ProgressionEngine.plan(run, settings: kg), edit: edit))
        run = result.run
        return result.changes
    }
}

@Suite("Planning")
struct PlanTests {
    @Test("Linear: rounded target weight, prefilled, linked to the slot")
    func linear() throws {
        let run = OneSlot(OneSlot.linear, kilograms: 61.3).run
        let plan = ProgressionEngine.plan(run, settings: kg)
        #expect(plan.name == "Only Day")
        #expect(plan.programRunID == run.id)
        let exercise = try #require(plan.exercises.first)
        #expect(exercise.exerciseID == Fixtures.bench.id)
        #expect(exercise.programSlotID == OneSlot.slotID)
        #expect(exercise.restSeconds == 200)
        #expect(exercise.sets.count == 3)
        for set in exercise.sets {
            #expect(set.target == SetTarget(reps: RepRange(5), weight: Weight(62.5, .kg)))
            #expect(set.weight == Weight(62.5, .kg))
            #expect(set.reps == 5)
            #expect(!set.isCompleted)
        }
    }

    @Test("Double progression prefills the bottom of the range")
    func doubleProgression() {
        let plan = ProgressionEngine.plan(OneSlot(OneSlot.double, kilograms: 40).run, settings: kg)
        #expect(plan.exercises[0].sets.map(\.reps) == [8, 8, 8])
        #expect(plan.exercises[0].sets[0].target?.reps == RepRange(8, 12))
    }

    @Test("Percentage uses the current week and marks AMRAP sets")
    func percentage() {
        var program = OneSlot(OneSlot.percentage, kilograms: 100, weeks: 2)
        #expect(ProgressionEngine.plan(program.run, settings: kg).exercises[0].sets.map(\.target)
            == [SetTarget(reps: RepRange(5), weight: Weight(50, .kg))])
        program.run.week = 1
        #expect(ProgressionEngine.plan(program.run, settings: kg).exercises[0].sets.map(\.target)
            == [SetTarget(reps: RepRange(3), weight: Weight(60, .kg), isAMRAP: true)])
    }

    @Test("Rounds in the user's unit")
    func pounds() {
        // 100 kg is 220.46 lb.
        let plan = ProgressionEngine.plan(OneSlot(OneSlot.linear, kilograms: 100).run, settings: .defaults(for: .lb))
        #expect(plan.exercises[0].sets[0].weight?.isApproximatelyEqual(to: Weight(220, .lb)) == true)
    }
}

@Suite("Progression rules")
struct RuleTests {
    @Test("Linear success adds the increment and clears failures")
    func linearSuccess() {
        var program = OneSlot(OneSlot.linear, kilograms: 60, failures: 2)
        #expect(program.session() == [ProgressionChange(
            slotID: OneSlot.slotID, exerciseID: Fixtures.bench.id, from: Weight(60, .kg), to: Weight(62.5, .kg),
            reason: .increased)])
        #expect(program.failures == 0)
    }

    @Test("Three failures in a row deload by 10%, then counting restarts")
    func deload() {
        var program = OneSlot(OneSlot.linear, kilograms: 100)
        let miss: (inout WorkoutExercise) -> Void = { setReps([5, 5, 4], &$0) }
        #expect(program.session(miss).map(\.reason) == [.held])
        #expect(program.session(miss).map(\.reason) == [.held])
        #expect(program.weight == 100)
        #expect(program.failures == 2)
        let change = program.session(miss)
        #expect(change.map(\.reason) == [.deloaded])
        #expect(isClose(change[0].to, 90))
        #expect(program.failures == 0)
        #expect(program.session(miss).map(\.reason) == [.held])
        #expect(program.failures == 1)
    }

    @Test("A success between failures restarts the count")
    func failuresMustBeConsecutive() {
        var program = OneSlot(OneSlot.linear, kilograms: 100)
        let miss: (inout WorkoutExercise) -> Void = { setReps([4], &$0) }
        program.session(miss)
        program.session(miss)
        program.session()
        program.session(miss)
        #expect(program.weight == 102.5)
        #expect(program.failures == 1)
    }

    @Test("Fewer sets than prescribed fails a linear slot")
    func missingSet() {
        var program = OneSlot(OneSlot.linear, kilograms: 60)
        #expect(program.session { $0.sets.removeLast() }.map(\.reason) == [.held])
        #expect(program.failures == 1)
        #expect(program.session { $0.sets[2].completedAt = nil }.map(\.reason) == [.held])
        #expect(program.failures == 2)
    }

    @Test("Extra sets never hurt", arguments: [OneSlot.linear, OneSlot.double])
    func extraSets(rule: ProgressionRule) {
        var program = OneSlot(rule, kilograms: 60)
        let changes = program.session { exercise in
            setReps([12, 12, 12], &exercise)
            exercise.sets.insert(Fixtures.completedSet(40, x: 3), at: 0)
            exercise.sets.append(Fixtures.completedSet(50, x: 2, kind: .drop))
        }
        #expect(changes.map(\.reason) == [.increased])
    }

    @Test("Warm-ups do not stand in for missing sets, or count as performing the slot")
    func warmups() {
        var program = OneSlot(OneSlot.linear, kilograms: 60)
        #expect(program.session { $0.sets[0].kind = .warmup }.map(\.reason) == [.held])
        #expect(program.session { exercise in
            for index in exercise.sets.indices { exercise.sets[index].kind = .warmup }
        }.isEmpty)
        #expect(program.failures == 1)
    }

    @Test("Success compares with the rounded target, and the next weight builds on the stored one")
    func roundedTarget() {
        // Stored 61, planned and lifted 60.
        var program = OneSlot(OneSlot.linear, kilograms: 61)
        #expect(program.session().map(\.reason) == [.increased])
        #expect(program.weight == 63.5)
        // Sets added without a target use the planned weight too.
        #expect(program.session { exercise in
            exercise.sets[2] = Fixtures.completedSet(62.5, x: 5)
        }.map(\.reason) == [.increased])
        #expect(program.weight == 66)
    }

    @Test("Lifting another weight still follows the rule")
    func differentWeight() {
        var program = OneSlot(OneSlot.linear, kilograms: 60)
        func lift(_ kilograms: Double) -> (inout WorkoutExercise) -> Void {
            { exercise in for index in exercise.sets.indices { exercise.sets[index].weight = Weight(kilograms, .kg) } }
        }
        #expect(program.session(lift(80)).map(\.reason) == [.increased])
        #expect(program.weight == 62.5)
        #expect(program.session(lift(60)).map(\.reason) == [.held])
        #expect(program.weight == 62.5)
        #expect(program.session(lift(62.495)).map(\.reason) == [.increased])
    }

    @Test("Double progression waits until every set reaches the top")
    func doubleProgression() {
        var program = OneSlot(OneSlot.double, kilograms: 40)
        for reps in [[8, 8, 8], [12, 12, 11], [7, 6, 5], [12, 12]] {
            let changes = program.session { exercise in
                setReps(reps, &exercise)
                exercise.sets.removeLast(3 - reps.count)
            }
            #expect(changes.map(\.reason) == [.held])
        }
        #expect(program.weight == 40)
        #expect(program.session { setReps([12, 13, 12], &$0) }.map(\.reason) == [.increased])
        #expect(program.weight == 42.5)
    }

    @Test("Bodyweight sets without a weight count as nothing added")
    func bodyweight() {
        var program = OneSlot(OneSlot.double, kilograms: 0)
        #expect(program.session { exercise in
            setReps([12, 12, 12], &exercise)
            for index in exercise.sets.indices { exercise.sets[index].weight = nil }
        }.map(\.reason) == [.increased])
    }

    @Test("Percentage slots change only at the end of the cycle, even after a bad session")
    func percentage() {
        var program = OneSlot(OneSlot.percentage, kilograms: 100, weeks: 2)
        #expect(program.session().map(\.reason) == [.held])
        #expect(program.weight == 100)
        #expect(program.session { setReps([0], &$0) }.map(\.reason) == [.increased])
        #expect(program.weight == 105)
        #expect((program.run.cycle, program.run.week, program.run.dayIndex) == (1, 0, 0))
    }

    @Test("A slot with nothing checked is unchanged, but the day still moves on")
    func unchecked() {
        let run = BuiltInPrograms.makeRun(definition: BuiltInPrograms.fiveByFive, startingWeights: [:], unit: .kg, startedAt: Fixtures.now)
        let workout = perform(ProgressionEngine.plan(run, settings: kg)) { exercise in
            guard exercise.exerciseID == BuiltInExerciseID.benchPress else { return }
            for index in exercise.sets.indices { exercise.sets[index].completedAt = nil }
        }
        let (next, changes) = ProgressionEngine.advance(run, with: workout)
        #expect(changes.map(\.exerciseID) == [BuiltInExerciseID.backSquat, BuiltInExerciseID.barbellRow])
        #expect(next.slotStates[1] == run.slotStates[1])
        #expect(next.dayIndex == 1)
    }

    @Test("A swapped exercise leaves the planned slot alone")
    func swapped() {
        var program = OneSlot(OneSlot.linear, kilograms: 60)
        #expect(program.session { $0.exerciseID = Fixtures.row.id }.isEmpty)
        #expect(program.weight == 60)
        #expect(program.failures == 0)
    }
}

@Suite("Position")
struct PositionTests {
    @Test("The same workout twice changes nothing", arguments: BuiltInPrograms.all)
    func idempotent(definition: ProgramDefinition) {
        var run = BuiltInPrograms.makeRun(definition: definition, startingWeights: [:], unit: .kg, startedAt: Fixtures.now)
        // The last day of the last week, where a repeat would do the most damage.
        run.week = definition.weeksPerCycle - 1
        run.dayIndex = definition.days.count - 1
        let workout = perform(ProgressionEngine.plan(run, settings: kg))
        let first = ProgressionEngine.advance(run, with: workout)
        #expect(first.run.lastAppliedWorkoutID == workout.id)
        #expect(first.run.cycle == 1)
        let second = ProgressionEngine.advance(first.run, with: workout)
        #expect(second.run == first.run)
        #expect(second.changes.isEmpty)
    }

    @Test("A workout from another run changes nothing")
    func otherRun() {
        let run = OneSlot(OneSlot.linear, kilograms: 60).run
        var workout = perform(ProgressionEngine.plan(run, settings: kg))
        workout.programRunID = UUID()
        let result = ProgressionEngine.advance(run, with: workout)
        #expect(result.run == run)
        #expect(result.changes.isEmpty)
    }

    @Test("Skipping moves the position only")
    func skip() {
        let run = BuiltInPrograms.makeRun(
            definition: BuiltInPrograms.fiveByFive, startingWeights: [BuiltInExerciseID.backSquat: Weight(60, .kg)],
            unit: .kg, startedAt: Fixtures.now)
        var expected = run
        expected.dayIndex = 1
        #expect(ProgressionEngine.skip(run) == expected)
        expected.dayIndex = 0
        expected.cycle = 1
        #expect(ProgressionEngine.skip(ProgressionEngine.skip(run)) == expected)
    }

    @Test("Skipping a whole 5/3/1 cycle raises every training max once")
    func skipCycle() {
        let start = BuiltInPrograms.makeRun(
            definition: BuiltInPrograms.fiveThreeOne,
            startingWeights: Dictionary(uniqueKeysWithValues: BuiltInPrograms.fiveThreeOne.days.flatMap(\.slots).map {
                ($0.exerciseID, Weight(100, .kg))
            }),
            unit: .kg, startedAt: Fixtures.now)
        var run = start
        for _ in 0..<15 { run = ProgressionEngine.skip(run) }
        #expect(run.slotStates == start.slotStates)
        #expect((run.cycle, run.week, run.dayIndex) == (0, 3, 3))
        run = ProgressionEngine.skip(run)
        #expect((run.cycle, run.week, run.dayIndex) == (1, 0, 0))
        // Press and bench go from 90 to 92.5, deadlift and squat to 95. Accessories stay at 100.
        let expected = [92.5, 100, 100, 95, 100, 100, 92.5, 100, 100, 100, 95, 100, 100, 100]
        #expect(run.slotStates.map(\.weight.kilograms) == expected)
        #expect(run.lastAppliedWorkoutID == nil)
    }
}

@Suite("Malformed runs")
struct MalformedRunTests {
    @Test("A slot without a state is planned without weights and never progresses")
    func missingState() {
        var program = OneSlot(OneSlot.linear, kilograms: 60)
        program.run.slotStates = []
        let plan = ProgressionEngine.plan(program.run, settings: kg)
        #expect(plan.exercises[0].sets.count == 3)
        #expect(plan.exercises[0].sets.allSatisfy { $0.weight == nil && $0.target?.weight == nil && $0.reps == 5 })
        #expect(program.session().isEmpty)
        #expect(program.run.slotStates.isEmpty)
        #expect(program.run.week == 0)
        #expect(program.run.cycle == 1)
    }

    @Test("A position out of range counts as the first", arguments: [-1, 99])
    func position(bad: Int) {
        var run = BuiltInPrograms.makeRun(definition: BuiltInPrograms.fiveThreeOne, startingWeights: [:], unit: .kg, startedAt: Fixtures.now)
        run.dayIndex = bad
        run.week = bad
        #expect(ProgressionEngine.plan(run, settings: kg).name == "Press Day")
        #expect(ProgressionEngine.plan(run, settings: kg).exercises[0].sets.last?.target?.isAMRAP == true)
        let next = ProgressionEngine.skip(run)
        #expect((next.cycle, next.week, next.dayIndex) == (0, 0, 1))
        #expect(next.slotStates == run.slotStates)
    }

    @Test("A program without days stays put")
    func noDays() {
        var run = OneSlot(OneSlot.linear, kilograms: 60).run
        run.definition.days = []
        let plan = ProgressionEngine.plan(run, settings: kg)
        #expect(plan.name == "Test")
        #expect(plan.exercises.isEmpty)
        #expect(ProgressionEngine.skip(run) == run)
        let workout = perform(plan)
        let result = ProgressionEngine.advance(run, with: workout)
        #expect(result.changes.isEmpty)
        #expect(result.run.dayIndex == 0)
        #expect(result.run.lastAppliedWorkoutID == workout.id)
    }

    @Test("Percentage weeks repeat when too few, and empty rules plan nothing")
    func shortRules() {
        var program = OneSlot(OneSlot.percentage, kilograms: 100, weeks: 3)
        program.run.week = 2
        #expect(isClose(ProgressionEngine.plan(program.run, settings: kg).exercises[0].sets[0].weight, 50))
        let empty = OneSlot(.percentage(weeks: [], cycleIncrementKg: 5), kilograms: 100)
        #expect(ProgressionEngine.plan(empty.run, settings: kg).exercises.isEmpty)
        let negative = OneSlot(.doubleProgression(sets: -1, reps: RepRange(8, 12), incrementKg: 1), kilograms: 100)
        #expect(ProgressionEngine.plan(negative.run, settings: kg).exercises.isEmpty)
    }
}
