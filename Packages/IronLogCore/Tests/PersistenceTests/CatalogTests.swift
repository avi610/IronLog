import Domain
import Foundation
import Testing
import TestSupport

@testable import Persistence

@Suite("Exercise catalog")
struct CatalogTests {
    @Test("Entries are unique, plainly named and cover every muscle and kind of equipment")
    func validity() throws {
        let catalog = try ExerciseCatalog.load()
        #expect((140...180).contains(catalog.count))
        #expect(Set(catalog.map(\.id)).count == catalog.count)
        #expect(Set(catalog.map { $0.name.lowercased() }).count == catalog.count)
        #expect(Set(catalog.map(\.primaryMuscle)) == Set(Muscle.allCases))
        #expect(Set(catalog.map(\.equipment)) == Set(Equipment.allCases))
        for exercise in catalog {
            #expect(!exercise.name.isEmpty && exercise.name == exercise.name.trimmingCharacters(in: .whitespaces))
            #expect(!exercise.secondaryMuscles.contains(exercise.primaryMuscle), "\(exercise.name)")
            #expect(Set(exercise.secondaryMuscles).count == exercise.secondaryMuscles.count, "\(exercise.name)")
            #expect(!exercise.isCustom && !exercise.isArchived)
        }
    }

    @Test("Lifts used by built-in programs have their fixed IDs", arguments: [
        (BuiltInExerciseID.backSquat, "Back Squat"), (BuiltInExerciseID.benchPress, "Bench Press"),
        (BuiltInExerciseID.deadlift, "Deadlift"), (BuiltInExerciseID.overheadPress, "Overhead Press"),
        (BuiltInExerciseID.barbellRow, "Barbell Row"), (BuiltInExerciseID.romanianDeadlift, "Romanian Deadlift"),
        (BuiltInExerciseID.inclineDumbbellPress, "Incline Dumbbell Press"),
        (BuiltInExerciseID.latPulldown, "Lat Pulldown"), (BuiltInExerciseID.seatedCableRow, "Seated Cable Row"),
        (BuiltInExerciseID.dumbbellShoulderPress, "Dumbbell Shoulder Press"),
        (BuiltInExerciseID.lateralRaise, "Dumbbell Lateral Raise"), (BuiltInExerciseID.dumbbellCurl, "Dumbbell Curl"),
        (BuiltInExerciseID.tricepsPushdown, "Triceps Pushdown"), (BuiltInExerciseID.legPress, "Leg Press"),
        (BuiltInExerciseID.legCurl, "Lying Leg Curl"), (BuiltInExerciseID.legExtension, "Leg Extension"),
        (BuiltInExerciseID.standingCalfRaise, "Standing Calf Raise"), (BuiltInExerciseID.pullUp, "Pull-Up"),
        (BuiltInExerciseID.plank, "Plank"),
    ])
    func builtInIDs(id: UUID, name: String) throws {
        #expect(try ExerciseCatalog.load().first { $0.id == id }?.name == name)
    }

    @Test("Load kind and metric are right for the unusual lifts", arguments: [
        ("Pull-Up", LoadKind.bodyweight, SetMetric.reps), ("Triceps Dip", .bodyweight, .reps),
        ("Assisted Pull-Up Machine", .assisted, .reps), ("Assisted Dip Machine", .assisted, .reps),
        ("Plank", .bodyweight, .duration), ("Farmer's Carry", .external, .duration), ("Back Squat", .external, .reps),
    ])
    func kinds(name: String, loadKind: LoadKind, metric: SetMetric) throws {
        let exercise = try #require(try ExerciseCatalog.load().first { $0.name == name })
        #expect(exercise.loadKind == loadKind)
        #expect(exercise.metric == metric)
    }
}

@Suite("Launch")
struct LaunchTests {
    @Test("First launch seeds the catalog and default settings")
    func firstLaunch() async throws {
        let store = try await memoryStore()
        #expect(await current(store.exercises.observeAll()) == (try ExerciseCatalog.load()))
        #expect(await current(store.settings.observe()) == .defaults(for: .kg))
        #expect(await current(store.workouts.observeCompleted()) == [])
        #expect(try await store.workouts.loadActive() == nil)
    }

    @Test("The first unit follows the measurement system", arguments: [
        (Locale.MeasurementSystem.us, WeightUnit.lb), (.metric, .kg), (.uk, .kg),
    ])
    func unit(system: Locale.MeasurementSystem, unit: WeightUnit) async throws {
        let store = try await LocalStore.inMemory(measurementSystem: system)
        #expect(await current(store.settings.observe()) == .defaults(for: unit))
    }

    @Test("Later launches add missing exercises and overwrite nothing")
    func seedingTwice() async throws {
        try await withStoreFile { url in
            var edited = Fixtures.bench
            edited.name = "My Bench"
            edited.notes = "Pause"
            let kept = [edited, Everything.customExercise]
            do {
                let store = try await LocalStore.open(at: url, measurementSystem: .metric)
                var snapshot = try await store.backup.exportSnapshot()
                snapshot.exercises = kept
                try await store.backup.replaceAll(with: snapshot)
            }
            // A different measurement system must not change the saved unit.
            let store = try await LocalStore.open(at: url, measurementSystem: .us)
            let added = try ExerciseCatalog.load().filter { $0.id != edited.id }
            #expect(await current(store.exercises.observeAll()) == kept + added)
            #expect(await current(store.settings.observe())?.unit == .kg)
        }
    }

    @Test("Everything survives a relaunch")
    func relaunch() async throws {
        try await withStoreFile { url in
            let before: StreamValues
            do {
                let store = try await LocalStore.open(at: url, now: { Fixtures.now })
                var snapshot = Everything.snapshot
                snapshot.exercises = try ExerciseCatalog.load() + [Everything.customExercise]
                try await store.backup.replaceAll(with: snapshot)
                before = await StreamValues(store)
            }
            let store = try await LocalStore.open(at: url, now: { Fixtures.now })
            #expect(await StreamValues(store) == before)
            var expected = Everything.snapshot
            expected.exercises = try ExerciseCatalog.load() + [Everything.customExercise]
            #expect(try await store.backup.exportSnapshot() == expected)
        }
    }

    @Test("A file that is not a store fails to open and is left alone")
    func damagedFile() async throws {
        try await withStoreFile { url in
            try FileManager.default.createDirectory(
                at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            let junk = Data(repeating: 0x41, count: 8_192)
            try junk.write(to: url)
            await #expect(throws: (any Error).self) { _ = try await LocalStore.open(at: url) }
            #expect(try Data(contentsOf: url) == junk)
        }
    }

    @Test("Opened from the main actor, storage still works off the main thread")
    @MainActor
    func offMainThread() async throws {
        let store = try await LocalStore.open(
            location: .memory, measurementSystem: .metric, now: { Fixtures.now },
            willSave: { #expect(!Thread.isMainThread) })
        try await store.routines.save(Fixtures.pushRoutine)
    }
}
