import Domain
import Foundation
import Testing
import TestSupport

@testable import Persistence

@Suite("Saving and loading")
struct RoundTripTests {
    @Test("A backup holding every type comes back identical, in order")
    func everything() async throws {
        let store = try await memoryStore()
        try await store.backup.replaceAll(with: Everything.snapshot)
        #expect(try await store.backup.exportSnapshot() == Everything.snapshot)
        #expect(try await store.workouts.loadActive() == Everything.snapshot.activeWorkout)
        #expect(await current(store.settings.observe()) == Everything.snapshot.settings)
        #expect(await current(store.programs.observeRuns()) == Everything.runs)
        #expect(await current(store.routines.observeAll())?.map(\.name) == ["First", "Second"])
    }

    @Test("Saving one at a time gives the same result as the in-memory reference")
    func matchesReference() async throws {
        let store = try await memoryStore()
        let reference = InMemoryStore()
        var empty = try await reference.backup.exportSnapshot()
        empty.exercises = []
        try await store.backup.replaceAll(with: empty)

        let source = Everything.snapshot
        for pair in [(store.exercises, store.routines, store.workouts, store.programs, store.settings),
                     (reference.exercises, reference.routines, reference.workouts, reference.programs, reference.settings)] {
            for exercise in source.exercises { try await pair.0.save(exercise) }
            for routine in source.routines { try await pair.1.save(routine) }
            for workout in source.workouts { try await pair.2.save(workout) }
            for run in source.programRuns { try await pair.3.save(run) }
            try await pair.2.saveActive(source.activeWorkout)
            try await pair.4.update(source.settings)
        }
        #expect(try await store.backup.exportSnapshot() == reference.backup.exportSnapshot())
        #expect(await current(store.workouts.observeCompleted()) == current(reference.workouts.observeCompleted()))
        for id in source.exercises.map(\.id) {
            #expect(try await store.workouts.history(exerciseID: id, limit: nil)
                == reference.workouts.history(exerciseID: id, limit: nil))
        }
    }

    @Test("Saving again replaces every field, including clearing optional ones")
    func updates() async throws {
        let store = try await memoryStore()
        try await store.backup.replaceAll(with: Everything.snapshot)

        let old = Everything.fullWorkout
        let workout = Workout(
            id: old.id, name: "Edited", startedAt: Fixtures.now, endedAt: Fixtures.now,
            exercises: [old.exercises[2], old.exercises[0]])
        try await store.workouts.save(workout)
        #expect(try await store.workouts.workout(id: old.id) == workout)
        #expect(try await store.workouts.history(exerciseID: Fixtures.bench.id, limit: nil) == [])

        var run = Everything.runs[0]
        run.lastAppliedWorkoutID = nil
        run.slotStates = []
        run.week = 0
        try await store.programs.save(run)
        #expect(await current(store.programs.observeRuns())?.first == run)

        let routine = Routine(id: Everything.routines[0].id, name: "Bare", sortIndex: 5, updatedAt: Fixtures.now)
        try await store.routines.save(routine)
        #expect(await current(store.routines.observeAll())?.last == routine)

        try await store.workouts.saveActive(ActiveWorkoutState(workout: Everything.bareWorkout))
        #expect(try await store.workouts.loadActive() == ActiveWorkoutState(workout: Everything.bareWorkout))
        try await store.workouts.saveActive(nil)
        #expect(try await store.workouts.loadActive() == nil)
    }

    @Test("Long lists of sets and exercises keep their order")
    func order() async throws {
        let store = try await memoryStore()
        let exerciseIDs = try ExerciseCatalog.load().map(\.id).shuffled()
        let workout = Fixtures.workout(daysAgo: 1, exercises: exerciseIDs.prefix(40).map { id in
            WorkoutExercise(exerciseID: id, sets: (0..<30).map { Fixtures.completedSet(Double($0), x: 1) })
        })
        try await store.workouts.save(workout)
        #expect(try await store.workouts.workout(id: workout.id) == workout)
        #expect(await current(store.workouts.observeCompleted())?.first?.exerciseIDs == Array(exerciseIDs.prefix(40)))
    }

    @Test("Unknown IDs are ignored")
    func unknownIDs() async throws {
        let store = try await memoryStore()
        let before = await StreamValues(store)
        try await store.exercises.removeOrArchive(id: UUID())
        try await store.routines.delete(id: UUID())
        try await store.workouts.delete(id: UUID())
        #expect(try await store.workouts.workout(id: UUID()) == nil)
        #expect(await StreamValues(store) == before)
    }
}

@Suite("Workouts")
struct WorkoutStorageTests {
    @Test("History is newest first, limited, and skips unfinished workouts")
    func history() async throws {
        let store = try await memoryStore()
        let workouts = [3.0, 1, 2].map { days in
            Fixtures.workout(daysAgo: days, exercises: [
                WorkoutExercise(exerciseID: Fixtures.bench.id, sets: [Fixtures.completedSet(days, x: 5)]),
                WorkoutExercise(exerciseID: Fixtures.bench.id, sets: [Fixtures.completedSet(days + 100, x: 5)]),
            ])
        }
        for workout in workouts { try await store.workouts.save(workout) }
        try await store.workouts.save(
            Workout(name: "Open", startedAt: Fixtures.now, exercises: [WorkoutExercise(exerciseID: Fixtures.bench.id)]))

        let all = try await store.workouts.history(exerciseID: Fixtures.bench.id, limit: nil)
        #expect(all.compactMap { $0.performed.sets.first?.weight?.kilograms } == [1, 101, 2, 102, 3, 103])
        #expect(try await store.workouts.history(exerciseID: Fixtures.bench.id, limit: 3) == Array(all.prefix(3)))
        #expect(try await store.workouts.history(exerciseID: Fixtures.bench.id, limit: 0) == [])
        #expect(await current(store.workouts.observeCompleted())?.map(\.id) == [1, 2, 0].map { workouts[$0].id })
    }

    @Test("Moving a workout's date moves it in history")
    func changedDate() async throws {
        let store = try await memoryStore()
        let sets = [WorkoutExercise(exerciseID: Fixtures.bench.id, sets: [Fixtures.completedSet(50, x: 5)])]
        var older = Fixtures.workout(daysAgo: 5, exercises: sets)
        let newer = Fixtures.workout(daysAgo: 2, exercises: sets)
        try await store.workouts.save(older)
        try await store.workouts.save(newer)
        older.startedAt = Fixtures.daysAgo(1)
        try await store.workouts.save(older)
        #expect(try await store.workouts.history(exerciseID: Fixtures.bench.id, limit: nil).map(\.workoutID)
            == [older.id, newer.id])
        try await store.workouts.delete(id: older.id)
        #expect(try await store.workouts.history(exerciseID: Fixtures.bench.id, limit: nil).map(\.workoutID) == [newer.id])
        #expect(await current(store.workouts.observeCompleted())?.map(\.id) == [newer.id])
    }

    @Test("Summaries count checked sets, and volume excludes warm-ups")
    func summary() async throws {
        let store = try await memoryStore()
        let workout = Fixtures.workout(daysAgo: 1, exercises: [
            WorkoutExercise(exerciseID: Fixtures.bench.id, sets: [
                Fixtures.completedSet(20, x: 10, kind: .warmup), Fixtures.completedSet(100, x: 5),
                SetEntry(weight: Weight(100, .kg), reps: 5),
            ]),
            WorkoutExercise(exerciseID: Fixtures.pullUp.id, sets: [Fixtures.completedSet(10, x: 5)]),
        ])
        try await store.workouts.save(workout)
        let summary = try #require(await current(store.workouts.observeCompleted())?.first)
        #expect(summary.completedSetCount == 3)
        #expect(summary.volumeKilograms == 550)
    }

    @Test("Changing how an exercise is counted updates stored volume, and only then")
    func volumeRecompute() async throws {
        let store = try await memoryStore()
        let mixed = Fixtures.workout(daysAgo: 1, exercises: [
            WorkoutExercise(exerciseID: Fixtures.bench.id, sets: [Fixtures.completedSet(100, x: 5)]),
            WorkoutExercise(exerciseID: Fixtures.squat.id, sets: [Fixtures.completedSet(50, x: 2)]),
            WorkoutExercise(exerciseID: Fixtures.bench.id, sets: [Fixtures.completedSet(10, x: 1)]),
        ])
        let other = Fixtures.workout(daysAgo: 2, exercises: [
            WorkoutExercise(exerciseID: Fixtures.squat.id, sets: [Fixtures.completedSet(60, x: 1)])
        ])
        try await store.workouts.save(mixed)
        try await store.workouts.save(other)

        func volumes(after change: @escaping @Sendable (inout Exercise) -> Void) async throws -> [Double]? {
            try await emission(from: store.workouts.observeCompleted()) {
                var bench = try #require(
                    await current(store.exercises.observeAll())?.first { $0.id == Fixtures.bench.id })
                change(&bench)
                try await store.exercises.save(bench)
            }?.map(\.volumeKilograms)
        }
        #expect(try await volumes { $0.loadKind = .assisted } == [100, 60])
        #expect(try await volumes { $0.loadKind = .bodyweight } == [610, 60])
        #expect(try await volumes { $0.metric = .duration } == [100, 60])
        #expect(try await volumes { $0.metric = .reps } == [610, 60])
        #expect(try await volumes { $0.name = "Renamed" } == nil)
    }

    @Test("Adding an exercise that old workouts already mention gives them volume")
    func lateExercise() async throws {
        let store = try await memoryStore()
        let custom = Exercise(name: "Mine", primaryMuscle: .chest, equipment: .other, isCustom: true)
        try await store.workouts.save(Fixtures.workout(daysAgo: 1, exercises: [
            WorkoutExercise(exerciseID: custom.id, sets: [Fixtures.completedSet(10, x: 3)])
        ]))
        #expect(await current(store.workouts.observeCompleted())?.first?.volumeKilograms == 0)
        try await store.exercises.save(custom)
        #expect(await current(store.workouts.observeCompleted())?.first?.volumeKilograms == 30)
    }
}

@Suite("All or nothing")
struct TransactionTests {
    @Test("Finishing stores the workout and run and clears the active workout")
    func finish() async throws {
        let store = try await memoryStore()
        var program = run()
        try await store.programs.save(program)
        let workout = Fixtures.workout(daysAgo: 0, exercises: [])
        try await store.workouts.saveActive(ActiveWorkoutState(workout: workout))
        program.dayIndex = 1
        program.lastAppliedWorkoutID = workout.id
        try await store.workouts.finish(workout, updatedRun: program)
        #expect(try await store.workouts.loadActive() == nil)
        #expect(try await store.workouts.workout(id: workout.id) == workout)
        #expect(await current(store.workouts.observeCompleted())?.map(\.id) == [workout.id])
        #expect(await current(store.programs.observeRuns()) == [program])
    }

    @Test("A failed finish changes nothing, and trying again works", arguments: [true, false])
    func finishFailure(failAtSave: Bool) async throws {
        let (store, failure) = try await failingStore()
        try await store.backup.replaceAll(with: Everything.snapshot)
        let saved = try await store.backup.exportSnapshot()
        let streams = await StreamValues(store)

        var workout = Everything.fullWorkout
        workout.exercises.removeLast()
        var program = Everything.runs[1]
        program.status = .active
        var broken = program
        if failAtSave {
            failure.set(true)
        } else {
            // JSON cannot hold NaN, so this fails after the workout has been written.
            broken.slotStates = [SlotState(slotID: UUID(), weight: Weight(kilograms: .nan))]
        }
        let attempt = (workout, broken)
        let sent = try await emission(from: store.workouts.observeCompleted()) {
            await #expect(throws: (any Error).self) {
                try await store.workouts.finish(attempt.0, updatedRun: attempt.1)
            }
        }
        #expect(sent == nil)
        failure.set(false)
        #expect(try await store.backup.exportSnapshot() == saved)
        #expect(await StreamValues(store) == streams)

        try await store.workouts.finish(workout, updatedRun: program)
        #expect(try await store.workouts.workout(id: workout.id) == workout)
        #expect(try await store.workouts.loadActive() == nil)
    }

    enum ReplaceFailure: CaseIterable { case save, encoding, duplicate }

    @Test("A failed replace changes nothing, on disk or in streams", arguments: ReplaceFailure.allCases)
    func replaceFailure(kind: ReplaceFailure) async throws {
        try await withStoreFile { url in
            let failure = FailureSwitch()
            let saved: BackupSnapshot
            do {
                let store = try await LocalStore.open(
                    location: .file(url), measurementSystem: .metric, now: { Fixtures.now },
                    willSave: { try failure.check() })
                try await store.workouts.save(Everything.fullWorkout)
                try await store.routines.save(Fixtures.pushRoutine)
                try await store.workouts.saveActive(ActiveWorkoutState(workout: Everything.unfinishedWorkout))
                saved = try await store.backup.exportSnapshot()
                let streams = await StreamValues(store)

                var snapshot = Everything.snapshot
                switch kind {
                case .save: failure.set(true)
                case .encoding: snapshot.settings.plates = [Weight(kilograms: .infinity)]
                case .duplicate: snapshot.workouts.append(snapshot.workouts[0])
                }
                let attempt = snapshot
                let sent = try await emission(from: store.exercises.observeAll()) {
                    await #expect(throws: (any Error).self) { try await store.backup.replaceAll(with: attempt) }
                }
                #expect(sent == nil)
                #expect(await StreamValues(store) == streams)
                #expect(try await store.backup.exportSnapshot() == saved)
            }
            let reopened = try await LocalStore.open(at: url, now: { Fixtures.now })
            #expect(try await reopened.backup.exportSnapshot() == saved)
        }
    }

    @Test("Replacing clears old data and can reuse the same IDs")
    func replace() async throws {
        let store = try await memoryStore()
        try await store.backup.replaceAll(with: Everything.snapshot)
        var next = Everything.snapshot
        next.workouts = [Everything.fullWorkout]
        next.workouts[0].name = "Same ID"
        next.routines = []
        next.programRuns = []
        next.activeWorkout = nil
        try await store.backup.replaceAll(with: next)
        #expect(try await store.backup.exportSnapshot() == next)
        #expect(await current(store.routines.observeAll()) == [])
        #expect(await current(store.workouts.observeCompleted())?.map(\.name) == ["Same ID"])
        #expect(try await store.workouts.history(exerciseID: Fixtures.squat.id, limit: nil).count == 2)
    }
}

@Suite("Streams")
struct StreamTests {
    @Test("Only the feeds that changed emit")
    func onlyChanged() async throws {
        let store = try await memoryStore()
        #expect(try await emission(from: store.routines.observeAll()) {
            try await store.routines.save(Fixtures.pushRoutine)
        } == [Fixtures.pushRoutine])
        #expect(try await emission(from: store.exercises.observeAll()) {
            try await store.routines.delete(id: Fixtures.pushRoutine.id)
        } == nil)
        #expect(try await emission(from: store.workouts.observeCompleted()) {
            try await store.workouts.saveActive(ActiveWorkoutState(workout: Everything.unfinishedWorkout))
        } == nil)
        #expect(try await emission(from: store.programs.observeRuns()) {
            try await store.workouts.finish(Everything.fullWorkout, updatedRun: nil)
        } == nil)
        #expect(try await emission(from: store.settings.observe()) {
            try await store.settings.update(.defaults(for: .kg))
        } == nil)
        #expect(try await emission(from: store.settings.observe()) {
            try await store.settings.update(.defaults(for: .lb))
        } == .defaults(for: .lb))
    }

    @Test("Writes from many tasks all land, and the stream ends on the final state")
    func concurrentWrites() async throws {
        let store = try await memoryStore()
        try await withThrowingTaskGroup(of: Void.self) { group in
            for index in 0..<30 {
                group.addTask {
                    try await store.workouts.save(Fixtures.workout("\(index)", daysAgo: Double(index), exercises: []))
                }
            }
            try await group.waitForAll()
        }
        #expect(await current(store.workouts.observeCompleted())?.map(\.name) == (0..<30).map(String.init))
    }
}

@Suite("Exercises, routines and programs")
struct RulesTests {
    enum Use: CaseIterable { case workout, routine, program, active }

    @Test("A custom exercise in use is archived, not deleted", arguments: Use.allCases)
    func archivesUsed(use: Use) async throws {
        let store = try await memoryStore()
        let custom = Exercise(name: "Mine", primaryMuscle: .chest, equipment: .other, isCustom: true)
        try await store.exercises.save(custom)
        let performed = [WorkoutExercise(exerciseID: custom.id)]
        switch use {
        case .workout: try await store.workouts.save(Fixtures.workout(daysAgo: 1, exercises: performed))
        case .routine:
            try await store.routines.save(
                Routine(name: "R", exercises: [RoutineExercise(exerciseID: custom.id)], updatedAt: Fixtures.now))
        case .program: try await store.programs.save(run(exerciseID: custom.id, status: .ended))
        case .active:
            try await store.workouts.saveActive(
                ActiveWorkoutState(workout: Workout(name: "A", startedAt: Fixtures.now, exercises: performed)))
        }
        try await store.exercises.removeOrArchive(id: custom.id)
        #expect(await current(store.exercises.observeAll())?.first { $0.id == custom.id }?.isArchived == true)
    }

    @Test("Unused custom exercises are deleted; built-in ones are archived")
    func removal() async throws {
        let store = try await memoryStore()
        let custom = Exercise(name: "Mine", primaryMuscle: .chest, equipment: .other, isCustom: true)
        try await store.exercises.save(custom)
        try await store.exercises.removeOrArchive(id: custom.id)
        try await store.exercises.removeOrArchive(id: Fixtures.bench.id)
        let exercises = try #require(await current(store.exercises.observeAll()))
        #expect(!exercises.contains { $0.id == custom.id })
        #expect(exercises.first { $0.id == Fixtures.bench.id }?.isArchived == true)
    }

    @Test("Reordering sets the order; unlisted and unknown routines are left alone")
    func reorder() async throws {
        let store = try await memoryStore()
        let routines = (0..<4).map { Routine(name: "\($0)", sortIndex: $0, updatedAt: Fixtures.now) }
        for routine in routines { try await store.routines.save(routine) }
        try await store.routines.reorder(ids: [routines[2].id, UUID(), routines[0].id])
        let result = try #require(await current(store.routines.observeAll()))
        #expect(result.map(\.name) == ["2", "1", "0", "3"])
        #expect(result.map(\.sortIndex) == [0, 1, 2, 3])
    }

    @Test("At most one run is active")
    func oneActiveRun() async throws {
        let store = try await memoryStore()
        func statuses() async -> [ProgramStatus]? {
            await current(store.programs.observeRuns())?.map(\.status)
        }
        let (first, second, ended) = (run("1"), run("2"), run("3", status: .ended))
        try await store.programs.save(first)
        try await store.programs.save(ended)
        #expect(await statuses() == [.active, .ended])
        try await store.programs.save(second)
        #expect(await statuses() == [.paused, .ended, .active])
        try await store.workouts.finish(Fixtures.workout(daysAgo: 0, exercises: []), updatedRun: first)
        #expect(await statuses() == [.active, .ended, .paused])

        var snapshot = Everything.snapshot
        snapshot.programRuns = [first, ended, second]
        try await store.backup.replaceAll(with: snapshot)
        #expect(await statuses() == [.paused, .ended, .active])
    }
}
