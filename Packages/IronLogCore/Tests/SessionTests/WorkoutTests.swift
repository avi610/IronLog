import Domain
import Foundation
import Session
import Synchronization
import Testing
import TestSupport

@MainActor
@Suite("Prefill and previous values")
struct PrefillTests {
    private func lastTime(_ sets: [SetEntry], of exercise: Exercise = Fixtures.bench, daysAgo: Double = 3) -> Workout {
        Fixtures.workout(daysAgo: daysAgo, exercises: [WorkoutExercise(exerciseID: exercise.id, sets: sets)])
    }
    private func plan(_ sets: [SetTemplate], for exercise: Exercise = Fixtures.bench) -> WorkoutStart {
        .routine(Routine(name: "R", exercises: [RoutineExercise(exerciseID: exercise.id, sets: sets)], updatedAt: Fixtures.now))
    }

    @Test func targetThenLastPerformanceThenEmpty() async throws {
        let h = Harness(.with([
            lastTime([Fixtures.completedSet(70, x: 9), Fixtures.completedSet(72.5, x: 8), Fixtures.completedSet(75, x: 7)]),
            lastTime([Fixtures.completedSet(1, x: 1)], daysAgo: 10),
        ]))
        try await h.store.start(plan([
            SetTemplate(target: target(RepRange(5, 8), 80)), SetTemplate(target: target(RepRange(6, 10))),
            SetTemplate(target: target(nil, 90)), SetTemplate(),
        ]))
        let sets = h.exercises[0].sets
        #expect(sets.map { $0.weight?.kilograms } == [80, 72.5, 90, nil])
        #expect(sets.map(\.reps) == [5, 6, 7, nil])
        #expect(sets.map { h.store.previous[$0.id]?.reps } == [9, 8, 7, nil])
    }

    @Test func previousMatchesWithinTheSameKind() async throws {
        let h = Harness(.with([
            lastTime([Fixtures.completedSet(40, x: 10, kind: .warmup), Fixtures.completedSet(80, x: 5), Fixtures.completedSet(82, x: 4)])
        ]))
        try await h.store.start(plan([SetTemplate(), SetTemplate(kind: .warmup), SetTemplate(), SetTemplate(kind: .warmup)]))
        #expect(h.exercises[0].sets.map { $0.weight?.kilograms } == [80, 40, 82, nil])

        h.store.updateSet(id: h.set(0, 0).id) { $0.kind = .warmup }
        #expect(h.exercises[0].sets.map { h.store.previous[$0.id]?.weight?.kilograms } == [40, nil, 80, nil])
        #expect(h.set(0, 0).weight?.kilograms == 80)
    }

    @Test func sessionsWithNothingCheckedAreNotAPerformance() async throws {
        let h = Harness(.with([
            lastTime([SetEntry(weight: Weight(kilograms: 1), reps: 1)], daysAgo: 1),
            lastTime([Fixtures.completedSet(70, x: 9)], daysAgo: 5),
        ]))
        try await h.store.start(plan([SetTemplate()]))
        #expect(h.set(0, 0).reps == 9)
    }

    @Test func timedExercisesFillDurationNotReps() async throws {
        let h = Harness(.with([lastTime([SetEntry(duration: 60, completedAt: Fixtures.now)], of: Fixtures.plank)]))
        try await h.store.start(plan([
            SetTemplate(target: SetTarget(reps: RepRange(5))), SetTemplate(target: SetTarget(duration: 45)),
        ], for: Fixtures.plank))
        #expect(h.exercises[0].sets.map(\.duration) == [60, 45])
        #expect(h.exercises[0].sets.map(\.reps) == [nil, nil])
    }

    @Test func routinesGetNewIDsEachTime() async throws {
        let h = Harness()
        let source = routine([(Fixtures.bench, sets: 2)])
        try await h.store.start(.routine(source))
        let first = h.exercises
        #expect(h.store.state?.workout.routineID == source.id)
        #expect(first[0].id != source.exercises[0].id)
        #expect(Set(first[0].sets.map(\.id)).isDisjoint(with: source.exercises[0].sets.map(\.id)))
        try await h.store.discard()
        try await h.store.start(.routine(source))
        #expect(h.exercises[0].id != first[0].id)
        #expect(h.set(0, 0).id != first[0].sets[0].id)
    }

    @Test func repeatingCopiesValuesButNotChecksOrProgramLinks() async throws {
        var old = lastTime([Fixtures.completedSet(70, x: 9), Fixtures.completedSet(65, x: 9)], daysAgo: 9)
        old.programRunID = UUID()
        old.exercises[0].programSlotID = UUID()
        let h = Harness(.with([old, lastTime([Fixtures.completedSet(80, x: 5)], daysAgo: 2)]))
        try await h.store.start(.repeating(old))
        #expect(h.store.state?.workout.programRunID == nil)
        #expect(h.store.state?.workout.startedAt == Fixtures.now)
        #expect(h.store.state?.workout.endedAt == nil)
        #expect(h.exercises[0].programSlotID == nil)
        #expect(h.exercises[0].id != old.exercises[0].id)
        #expect(h.exercises[0].sets.allSatisfy { !$0.isCompleted })
        // The latest performance wins; the old workout's own values fill the rest.
        #expect(h.exercises[0].sets.map { $0.weight?.kilograms } == [80, 65])
    }

    @Test func programSessionsKeepTheirLinks() async throws {
        let h = Harness()
        let slot = UUID(), run = UUID()
        try await h.store.start(.program(PlannedSession(programRunID: run, name: "Day A", exercises: [
            WorkoutExercise(exerciseID: Fixtures.squat.id, programSlotID: slot, restSeconds: 180, sets: [SetEntry(target: target(RepRange(5), 100))])
        ])))
        #expect(h.store.state?.workout.programRunID == run)
        #expect(h.exercises[0].programSlotID == slot)
        #expect(h.set(0, 0).weight?.kilograms == 100)
        #expect(h.set(0, 0).reps == 5)
    }
}

@MainActor
@Suite("Checking sets and rest")
struct RestTests {
    @Test func checkingRecordsTheTimeAndStartsRest() async throws {
        let h = Harness()
        try await h.store.start(.routine(routine([(Fixtures.bench, sets: 2)])))
        h.time.advance(60)
        try h.toggle(0, 0)
        let rest = RestTimer(setID: h.set(0, 0).id, startedAt: h.time.now, endsAt: h.time.now.addingTimeInterval(90))
        #expect(h.set(0, 0).completedAt == h.time.now)
        #expect(h.store.state?.rest == rest)
        await h.store.flush()
        #expect(h.log.alerts == [.alert(rest)])
    }

    @Test func uncheckingCancelsOnlyItsOwnRest() async throws {
        let h = Harness()
        try await h.store.start(.routine(routine([(Fixtures.bench, sets: 3)])))
        try h.toggle(0, 0)
        try h.toggle(0, 1)
        let rest = h.store.state?.rest
        try h.toggle(0, 0)
        #expect(h.set(0, 0).completedAt == nil)
        #expect(h.store.state?.rest == rest)
        try h.toggle(0, 1)
        #expect(h.store.state?.rest == nil)
        await h.store.flush()
        #expect(h.log.alerts.last == .alertCancelled)
    }

    @Test func setsWithoutValuesCannotBeChecked() async throws {
        let h = Harness()
        try await h.store.start(.empty(name: "E"))
        await h.store.addExercises([Fixtures.bench.id, Fixtures.plank.id])
        let bench = h.set(0, 0).id, plank = h.set(1, 0).id
        h.store.updateSet(id: bench) { $0.weight = Weight(kilograms: 50); $0.duration = 30 }
        h.store.updateSet(id: plank) { $0.reps = 5 }
        #expect(throws: SessionError.missingValues(setID: bench)) { try h.store.toggleSet(id: bench) }
        #expect(throws: SessionError.missingValues(setID: plank)) { try h.store.toggleSet(id: plank) }
        #expect(h.store.state?.rest == nil)
        h.store.updateSet(id: bench) { $0.weight = nil; $0.reps = 5 }
        h.store.updateSet(id: plank) { $0.duration = 30 }
        try h.store.toggleSet(id: bench)
        try h.store.toggleSet(id: plank)
        let gone = UUID()
        #expect(throws: SessionError.setNotFound(gone)) { try h.store.toggleSet(id: gone) }
    }

    @Test func supersetRestWaitsForTheRound() async throws {
        let h = Harness()
        try await h.store.start(.routine(routine([(Fixtures.bench, sets: 3), (Fixtures.row, sets: 2)], superset: true)))
        try h.toggle(0, 0)
        #expect(h.store.state?.rest == nil)
        try h.toggle(1, 0)
        #expect(h.store.state?.rest?.setID == h.set(1, 0).id)
        h.store.skipRest()
        // Either exercise can go first in a round.
        try h.toggle(1, 1)
        #expect(h.store.state?.rest == nil)
        try h.toggle(0, 1)
        #expect(h.store.state?.rest?.setID == h.set(0, 1).id)
        h.store.skipRest()
        // The row has no third set, so the bench rests alone.
        try h.toggle(0, 2)
        #expect(h.store.state?.rest?.setID == h.set(0, 2).id)
    }

    @Test func warmupsDoNotShiftSupersetRounds() async throws {
        let h = Harness()
        try await h.store.start(.routine(routine([(Fixtures.bench, sets: 2), (Fixtures.row, sets: 1)], superset: true)))
        h.store.updateSet(id: h.set(0, 0).id) { $0.kind = .warmup }
        try h.toggle(0, 0)
        #expect(h.store.state?.rest != nil)
        h.store.skipRest()
        try h.toggle(0, 1)
        #expect(h.store.state?.rest == nil)
    }

    @Test func otherExercisesDoNotHoldUpRest() async throws {
        let h = Harness()
        try await h.store.start(.routine(routine([(Fixtures.bench, sets: 1), (Fixtures.row, sets: 1)])))
        try h.toggle(0, 0)
        #expect(h.store.state?.rest != nil)
    }

    @Test func adjustingAndSkipping() async throws {
        let h = Harness()
        try await h.store.start(.routine(routine([(Fixtures.bench, sets: 2)])))
        h.store.adjustRest(by: 15)
        #expect(h.store.state?.rest == nil)
        try h.toggle(0, 0)
        h.store.adjustRest(by: 15)
        #expect(h.store.state?.rest?.remaining(at: h.time.now) == 105)
        h.time.advance(200)
        h.store.adjustRest(by: 15)
        #expect(h.store.state?.rest?.remaining(at: h.time.now) == 15)
        h.store.adjustRest(by: -15)
        #expect(h.store.state?.rest == nil)
        try h.toggle(0, 1)
        h.store.skipRest()
        #expect(h.store.state?.rest == nil)
        await h.store.flush()
        #expect(h.log.alerts.count == 6)
        #expect(h.log.alerts.last == .alertCancelled)
        #expect(h.onDisk == h.store.state)
    }

    @Test func zeroRestStartsNoTimer() async throws {
        let h = Harness()
        try await h.store.start(.routine(routine([(Fixtures.bench, sets: 1)])))
        h.store.setRest(seconds: -5, for: h.exercises[0].id)
        #expect(h.exercises[0].restSeconds == 0)
        try h.toggle(0, 0)
        #expect(h.store.state?.rest == nil)
    }

    @Test func surfacesFollowEveryChangeInOrder() async throws {
        let h = Harness()
        try await h.store.start(.routine(routine([(Fixtures.bench, sets: 3)])))
        var states = [h.store.state]
        for index in 0..<3 {
            try h.toggle(0, index)
            states.append(h.store.state)
            h.store.skipRest()
            states.append(h.store.state)
        }
        await h.store.flush()
        #expect(h.log.activities == states)
        #expect(h.log.alerts.count == 6)
    }
}

@MainActor
@Suite("Editing exercises")
struct EditingTests {
    private func started(_ exercises: [(Exercise, sets: Int)], _ contents: InMemoryStore.Contents = .catalog) async throws -> Harness {
        let h = Harness(contents)
        try await h.store.start(.routine(routine(exercises)))
        return h
    }

    @Test func updateSetCannotCheckASet() async throws {
        let h = try await started([(Fixtures.bench, sets: 1)])
        let id = h.set(0, 0).id
        h.store.updateSet(id: id) { $0 = SetEntry(reps: 3, completedAt: Fixtures.now) }
        #expect(h.set(0, 0) == SetEntry(id: id, reps: 3))
    }

    @Test func addedSetsUseTheLastPerformance() async throws {
        let last = Fixtures.workout(daysAgo: 1, exercises: [
            WorkoutExercise(exerciseID: Fixtures.bench.id, sets: [Fixtures.completedSet(60, x: 8), Fixtures.completedSet(65, x: 7)])
        ])
        let h = try await started([(Fixtures.bench, sets: 1)], .with([last]))
        h.store.updateSet(id: h.set(0, 0).id) { $0.weight = nil }
        h.store.addSet(to: h.exercises[0].id)
        h.store.addSet(to: h.exercises[0].id)
        #expect(h.exercises[0].sets.map { $0.weight?.kilograms } == [nil, 65, nil])
        #expect(h.exercises[0].sets.map(\.reps) == [5, 7, nil])
        #expect(h.store.previous[h.set(0, 1).id]?.reps == 7)
    }

    @Test func removingTheRestingSetOrExerciseCancelsRest() async throws {
        let h = try await started([(Fixtures.bench, sets: 2), (Fixtures.row, sets: 1)])
        try h.toggle(0, 0)
        h.store.removeSet(id: h.set(0, 1).id)
        #expect(h.store.state?.rest != nil)
        h.store.removeSet(id: h.set(0, 0).id)
        #expect(h.store.state?.rest == nil)
        try h.toggle(1, 0)
        h.store.removeExercise(id: h.exercises[1].id)
        #expect(h.store.state?.rest == nil)
        #expect(h.exercises.count == 1)
        await h.store.flush()
        #expect(h.onDisk == h.store.state)
    }

    @Test func addedExercisesMirrorLastTimeAndUseDefaultRest() async throws {
        let last = Fixtures.workout(daysAgo: 1, exercises: [
            WorkoutExercise(exerciseID: Fixtures.squat.id, sets: [
                Fixtures.completedSet(60, x: 5, kind: .warmup), Fixtures.completedSet(100, x: 5),
            ])
        ])
        var contents = InMemoryStore.Contents.with([last])
        contents.settings.defaultRestSeconds = 77
        let h = try await started([(Fixtures.bench, sets: 1)], contents)
        await h.store.addExercises([Fixtures.squat.id, Fixtures.row.id])
        #expect(h.exercises.map(\.exerciseID) == [Fixtures.bench.id, Fixtures.squat.id, Fixtures.row.id])
        #expect(h.exercises[1].sets.map(\.kind) == [.warmup, .working])
        #expect(h.exercises[1].sets.map { $0.weight?.kilograms } == [60, 100])
        #expect(h.exercises[1].restSeconds == 77)
        #expect(h.exercises[2].sets.count == 1)
        await h.store.flush()
        #expect(h.onDisk == h.store.state)
    }

    @Test func editsMadeWhileAnExerciseLoadsAreKept() async throws {
        let h = try await started([(Fixtures.bench, sets: 1)])
        h.workouts.historyGate.close()
        async let added: Void = h.store.addExercises([Fixtures.squat.id])
        for _ in 0..<50 { await Task.yield() }
        try h.toggle(0, 0)
        h.workouts.historyGate.open()
        await added
        #expect(h.set(0, 0).isCompleted)
        #expect(h.exercises.count == 2)
    }

    @Test func replacingAnUntouchedExerciseSwapsItInPlace() async throws {
        let last = Fixtures.workout(daysAgo: 1, exercises: [
            WorkoutExercise(exerciseID: Fixtures.squat.id, sets: [Fixtures.completedSet(100, x: 3)])
        ])
        let h = try await started([(Fixtures.bench, sets: 2), (Fixtures.row, sets: 1)], .with([last]))
        let id = h.exercises[0].id
        await h.store.replaceExercise(id: id, with: Fixtures.squat.id)
        #expect(h.exercises.map(\.exerciseID) == [Fixtures.squat.id, Fixtures.row.id])
        #expect(h.exercises[0].id == id)
        // Reps still come from the plan; the bench weight does not carry over.
        #expect(h.exercises[0].sets.map { $0.weight?.kilograms } == [100, nil])
        #expect(h.exercises[0].sets.map(\.reps) == [5, 5])
        #expect(h.store.previous[h.set(0, 0).id]?.reps == 3)
    }

    @Test func replacingKeepsCheckedSetsOnTheOldExercise() async throws {
        let h = try await started([(Fixtures.bench, sets: 3)])
        try h.toggle(0, 0)
        let done = h.set(0, 0)
        let rest = h.store.state?.rest
        await h.store.replaceExercise(id: h.exercises[0].id, with: Fixtures.plank.id)
        #expect(h.exercises.map(\.exerciseID) == [Fixtures.bench.id, Fixtures.plank.id])
        #expect(h.exercises[0].sets == [done])
        #expect(h.exercises[1].sets.count == 2)
        #expect(h.exercises[1].sets.allSatisfy { $0.target == nil && $0.reps == nil && $0.weight == nil })
        #expect(h.store.state?.rest == rest)
    }

    @Test(arguments: [
        (IndexSet(integer: 0), 3, [1, 2, 0]), (IndexSet(integer: 2), 0, [2, 0, 1]),
        (IndexSet([0, 2]), 2, [1, 0, 2]), (IndexSet(integer: 1), 1, [0, 1, 2]), (IndexSet(integer: 9), 0, [0, 1, 2]),
    ])
    func moving(source: IndexSet, destination: Int, expected: [Int]) async throws {
        let h = try await started([(Fixtures.bench, sets: 1), (Fixtures.squat, sets: 1), (Fixtures.row, sets: 1)])
        let before = h.exercises
        h.store.moveExercises(fromOffsets: source, toOffset: destination)
        #expect(h.exercises == expected.map { before[$0] })
    }

    @Test func supersetsNeverHaveOneMember() async throws {
        let h = try await started([(Fixtures.bench, sets: 1), (Fixtures.squat, sets: 1), (Fixtures.row, sets: 1), (Fixtures.pullUp, sets: 1)])
        let ids = h.exercises.map(\.id)
        h.store.setSuperset(ids: [ids[0]])
        #expect(h.exercises.allSatisfy { $0.supersetGroup == nil })
        h.store.setSuperset(ids: [ids[0], ids[1]])
        h.store.setSuperset(ids: [ids[2], ids[3]])
        #expect(h.exercises.map(\.supersetGroup) == [1, 1, 2, 2])
        h.store.setSuperset(ids: [ids[1], ids[2], ids[3]])
        #expect(h.exercises.map(\.supersetGroup) == [nil, 3, 3, 3])
        h.store.clearSuperset(id: ids[1])
        #expect(h.exercises.map(\.supersetGroup) == [nil, nil, 3, 3])
        h.store.removeExercise(id: ids[2])
        #expect(h.exercises.map(\.supersetGroup) == [nil, nil, nil])
    }

    @Test func textIsSavedAfterThePause() async throws {
        let h = try await started([(Fixtures.bench, sets: 1)])
        h.store.rename("Heavy day")
        h.store.setNotes("Slept badly")
        h.store.setNotes("Seat 4", for: h.exercises[0].id)
        #expect(h.log.saves.count == 1)
        await h.clock.waitForSleeps(3)
        h.clock.advance(by: .milliseconds(300))
        await h.log.waitForSaves(2)
        #expect(h.onDisk?.workout.name == "Heavy day")
        #expect(h.onDisk?.workout.notes == "Slept badly")
        #expect(h.onDisk?.workout.exercises[0].notes == "Seat 4")
    }
}

@MainActor
@Suite("Finishing")
struct FinishingTests {
    private nonisolated static let slot = UUID()

    private func run(_ id: UUID, status: ProgramStatus = .active) -> ProgramRun {
        ProgramRun(
            id: id, definition: ProgramDefinition(id: UUID(), name: "P", summary: "", weeksPerCycle: 1, days: []),
            startedAt: Fixtures.daysAgo(30), slotStates: [], status: status)
    }
    private func session(_ runID: UUID) -> WorkoutStart {
        .program(PlannedSession(programRunID: runID, name: "Day A", exercises: [
            WorkoutExercise(exerciseID: Fixtures.squat.id, programSlotID: Self.slot, sets: [SetEntry(target: target(RepRange(5), 100))])
        ]))
    }
    private nonisolated static let change = ProgressionChange(
        slotID: slot, exerciseID: Fixtures.squat.id, from: Weight(kilograms: 100), to: Weight(kilograms: 105), reason: .increased)
    private static let advance: SessionDependencies.Advance = { run, workout in
        var next = run
        next.dayIndex += 1
        next.lastAppliedWorkoutID = workout.id
        return (next, [change])
    }

    @Test func keepsOnlyCheckedSetsAndSumsUp() async throws {
        let h = Harness()
        try await h.store.start(.routine(routine([(Fixtures.bench, sets: 3), (Fixtures.row, sets: 2)])))
        h.store.updateSet(id: h.set(0, 0).id) { $0.kind = .warmup }
        try h.toggle(0, 0)
        try h.toggle(0, 1)
        h.time.advance(1_800)
        let result = try await h.store.finish()
        #expect(result.workout.exercises.map(\.exerciseID) == [Fixtures.bench.id])
        #expect(result.workout.exercises[0].sets.count == 2)
        #expect(result.workout.endedAt == h.time.now)
        #expect(result.duration == 1_800)
        #expect(result.completedSetCount == 2)
        #expect(result.volumeKilograms == 250)
        #expect(h.memory.snapshot.workouts == [result.workout])
        #expect(h.store.previous.isEmpty)
    }

    @Test func sideEffectsFollowSuccess() async throws {
        let h = Harness()
        try await h.store.start(.routine(routine([(Fixtures.bench, sets: 1)])))
        try h.toggle(0, 0)
        let result = try await h.store.finish()
        await h.store.flush()
        await h.log.wait { $0.contains(.onFinished(result.workout.id)) }
        let events = h.log.events
        let stored = try #require(events.firstIndex(of: .finished))
        for effect in [EventLog.Event.alertCancelled, .activity(nil), .onFinished(result.workout.id)] {
            #expect(try #require(events.firstIndex(of: effect)) > stored)
        }
    }

    @Test func needsACheckedSet() async throws {
        let h = Harness()
        await #expect(throws: SessionError.noActiveWorkout) { try await h.store.finish() }
        try await h.store.start(.routine(routine([(Fixtures.bench, sets: 1)])))
        let before = h.store.state
        await #expect(throws: SessionError.nothingCompleted) { try await h.store.finish() }
        #expect(h.store.state == before)
        #expect(!h.store.isClosing)
    }

    @Test func checkedSetsWithClearedValuesBlockFinishing() async throws {
        let h = Harness()
        try await h.store.start(.routine(routine([(Fixtures.bench, sets: 1)])))
        try h.toggle(0, 0)
        let id = h.set(0, 0).id
        h.store.updateSet(id: id) { $0.reps = nil }
        await #expect(throws: SessionError.incompleteSets([id])) { try await h.store.finish() }
        #expect(h.store.state != nil)
    }

    @Test func advancesTheMatchingRunInTheSameCall() async throws {
        let mine = UUID(), other = UUID()
        let h = Harness(.with(runs: [run(other), run(mine)]), advance: Self.advance)
        try await h.store.start(session(mine))
        try h.toggle(0, 0)
        let result = try await h.store.finish()
        #expect(result.programChanges == [Self.change])
        #expect(h.memory.snapshot.runs.map(\.dayIndex) == [0, 1])
        #expect(h.memory.snapshot.runs[1].lastAppliedWorkoutID == result.workout.id)
    }

    @Test(arguments: [ProgramStatus.paused, .ended])
    func runsThatAreNotActiveStayPut(status: ProgramStatus) async throws {
        let id = UUID()
        let h = Harness(.with(runs: [run(id, status: status)]), advance: Self.advance)
        try await h.store.start(session(id))
        try h.toggle(0, 0)
        let result = try await h.store.finish()
        #expect(result.programChanges.isEmpty)
        #expect(h.memory.snapshot.runs[0].dayIndex == 0)
    }

    @Test func recordsCompareWithEarlierWorkoutsOnly() async throws {
        let calls = Mutex<[(sets: Int, earlier: [Date])]>([])
        let bench = { (days: Double) in
            Fixtures.workout(daysAgo: days, exercises: [WorkoutExercise(exerciseID: Fixtures.bench.id, sets: [Fixtures.completedSet(60, x: 5)])])
        }
        let h = Harness(
            .with([bench(-1), bench(2), bench(9)]),
            records: { performed, exercise, earlier in
                calls.withLock { $0.append((performed.sets.count, earlier.map(\.startedAt))) }
                return [PersonalRecord(exerciseID: exercise.id, setID: performed.sets[0].id, kind: .heaviestWeight)]
            })
        // The same exercise twice is judged once, with all its sets.
        try await h.store.start(.routine(routine([(Fixtures.bench, sets: 1), (Fixtures.bench, sets: 1)])))
        try h.toggle(0, 0)
        try h.toggle(1, 0)
        let result = try await h.store.finish()
        #expect(result.records.map(\.setID) == [result.workout.exercises[0].sets[0].id])
        #expect(calls.withLock { $0.map(\.sets) } == [2])
        #expect(calls.withLock { $0.first?.earlier } == [Fixtures.daysAgo(2), Fixtures.daysAgo(9)])
    }

    @Test func missingHistoryDoesNotUndoFinishing() async throws {
        let h = Harness()
        try await h.store.start(.routine(routine([(Fixtures.bench, sets: 1)])))
        try h.toggle(0, 0)
        h.workouts.fail { $0.history = true }
        let result = try await h.store.finish()
        #expect(result.records.isEmpty)
        #expect(h.store.state == nil)
        #expect(h.store.lastError == .historyUnavailable("disk full"))
        #expect(h.memory.snapshot.workouts.count == 1)
    }

    @Test func aNewWorkoutCanStartAfterwards() async throws {
        let h = Harness()
        try await h.store.start(.routine(routine([(Fixtures.bench, sets: 1)])))
        try h.toggle(0, 0)
        h.store.updateSet(id: h.set(0, 0).id) { $0.weight = Weight(kilograms: 62.5) }
        _ = try await h.store.finish()
        h.time.advance(60)
        try await h.store.start(.empty(name: "Next"))
        await h.store.addExercises([Fixtures.bench.id])
        await h.store.flush()
        #expect(h.set(0, 0).weight?.kilograms == 62.5)
        #expect(h.onDisk == h.store.state)
    }
}
