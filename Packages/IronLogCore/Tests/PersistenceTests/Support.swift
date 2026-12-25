import Domain
import Foundation
import Synchronization
import TestSupport

@testable import Persistence

struct SaveFailure: Error {}

/// Makes saves fail on demand.
final class FailureSwitch: Sendable {
    private let isOn = Mutex(false)
    func set(_ on: Bool) { isOn.withLock { $0 = on } }
    func check() throws { if isOn.withLock({ $0 }) { throw SaveFailure() } }
}

func failingStore() async throws -> (LocalStore, FailureSwitch) {
    let failure = FailureSwitch()
    let store = try await LocalStore.open(
        location: .memory, measurementSystem: .metric, now: { Fixtures.now }, willSave: { try failure.check() })
    return (store, failure)
}

func memoryStore() async throws -> LocalStore {
    try await LocalStore.inMemory(now: { Fixtures.now })
}

/// Runs `body` with a store file path in a folder that is removed afterwards.
func withStoreFile(_ body: (URL) async throws -> Void) async throws {
    let folder = FileManager.default.temporaryDirectory.appending(path: "IronLogTests-\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: folder) }
    try await body(folder.appending(path: "Data/IronLog.store"))
}

func current<Value: Sendable>(_ stream: AsyncStream<Value>) async -> Value? {
    var iterator = stream.makeAsyncIterator()
    return await iterator.next()
}

/// The value `stream` emitted because of `change`, or `nil` if it stayed silent.
func emission<Value: Sendable>(
    from stream: AsyncStream<Value>, during change: @escaping @Sendable () async throws -> Void
) async throws -> Value? {
    try await Task {
        var iterator = stream.makeAsyncIterator()
        _ = await iterator.next()
        try await change()
        // Sends happen before `change` returns. In a cancelled task `next()` returns
        // what is already buffered, or nil, instead of waiting.
        withUnsafeCurrentTask { $0?.cancel() }
        return await iterator.next()
    }.value
}

/// Everything the streams currently say.
struct StreamValues: Equatable {
    var exercises: [Exercise]?
    var routines: [Routine]?
    var workouts: [WorkoutSummary]?
    var runs: [ProgramRun]?
    var settings: AppSettings?

    init(_ store: LocalStore) async {
        exercises = await current(store.exercises.observeAll())
        routines = await current(store.routines.observeAll())
        workouts = await current(store.workouts.observeCompleted())
        runs = await current(store.programs.observeRuns())
        settings = await current(store.settings.observe())
    }
}

func run(
    _ name: String = "Program", exerciseID: UUID = Fixtures.squat.id, status: ProgramStatus = .active
) -> ProgramRun {
    let slot = ProgramSlot(
        id: UUID(), exerciseID: exerciseID, rule: .doubleProgression(sets: 3, reps: RepRange(8, 12), incrementKg: 2.5))
    return ProgramRun(
        definition: ProgramDefinition(
            id: UUID(), name: name, summary: "", weeksPerCycle: 1,
            days: [ProgramDay(id: UUID(), name: "A", slots: [slot])]),
        startedAt: Fixtures.now, slotStates: [SlotState(slotID: slot.id, weight: Weight(60, .kg))], status: status)
}

/// One backup holding every type, with each optional field both set and unset.
enum Everything {
    static let pounds = Weight(102.5, .lb)
    /// Dates with fractions of a second, which must survive exactly.
    static let date = Date(timeIntervalSinceReferenceDate: 790_000_000.123_456_7)

    static let customExercise = Exercise(
        name: "Zercher \"Squat\" 🏋️", primaryMuscle: .quads, secondaryMuscles: [.abs, .glutes, .upperBack],
        equipment: .other, loadKind: .assisted, metric: .duration, isCustom: true, isArchived: true, notes: "Line\nTwo")

    static let fullTarget = SetTarget(
        reps: RepRange(5, 8), weight: pounds, duration: 30.25, rpe: 8.5, isAMRAP: true)

    static let sets: [SetEntry] = SetKind.allCases.map {
        SetEntry(
            kind: $0, target: fullTarget, weight: pounds, reps: 5, duration: 41.7, rpe: 9.5, completedAt: date)
    } + [SetEntry(), SetEntry(target: SetTarget()), SetEntry(weight: Weight(kilograms: 0.1 + 0.2), reps: 0)]

    static let fullWorkout = Workout(
        name: "Full", startedAt: date, endedAt: date.addingTimeInterval(3_600.5), routineID: UUID(),
        programRunID: UUID(), notes: "Felt good",
        exercises: [
            WorkoutExercise(
                exerciseID: Fixtures.squat.id, programSlotID: UUID(), supersetGroup: 1, restSeconds: 0, notes: "Low bar",
                sets: sets),
            WorkoutExercise(exerciseID: Fixtures.bench.id),
            WorkoutExercise(exerciseID: Fixtures.squat.id, sets: sets.reversed().map { set in
                var set = set
                set.kind = .working
                return set
            }),
            WorkoutExercise(exerciseID: UUID(), sets: [Fixtures.completedSet(10, x: 10)]),
        ])
    static let bareWorkout = Workout(name: "", startedAt: date.addingTimeInterval(-86_400), endedAt: date)
    static let unfinishedWorkout = Workout(
        name: "Never ended", startedAt: date.addingTimeInterval(60),
        exercises: [WorkoutExercise(exerciseID: Fixtures.squat.id, sets: sets)])

    static let runs: [ProgramRun] = {
        let slots = [
            ProgramSlot(
                id: UUID(), exerciseID: Fixtures.squat.id,
                rule: .linear(sets: 3, reps: 5, incrementKg: 2.5, failuresBeforeDeload: 3, deloadFactor: 0.9)),
            ProgramSlot(
                id: UUID(), exerciseID: Fixtures.bench.id,
                rule: .doubleProgression(sets: 3, reps: RepRange(8, 12), incrementKg: 1.25), restSeconds: 45),
            ProgramSlot(
                id: UUID(), exerciseID: Fixtures.row.id,
                rule: .percentage(
                    weeks: [[PercentSet(0.65, reps: 5), PercentSet(0.85, reps: 5, isAMRAP: true)], []],
                    cycleIncrementKg: 5)),
        ]
        let definition = ProgramDefinition(
            id: UUID(), name: "Mixed", summary: "All rules", weeksPerCycle: 4,
            days: [ProgramDay(id: UUID(), name: "B", slots: slots), ProgramDay(id: UUID(), name: "A", slots: [])])
        return [
            ProgramRun(
                definition: definition, startedAt: date, cycle: 2, week: 3, dayIndex: 1,
                slotStates: slots.map { SlotState(slotID: $0.id, weight: pounds, consecutiveFailures: 2) },
                status: .active, lastAppliedWorkoutID: UUID()),
            ProgramRun(definition: definition, startedAt: date, slotStates: [], status: .ended),
            ProgramRun(definition: definition, startedAt: date, slotStates: [], status: .paused),
        ]
    }()

    static let routines = [
        Routine(
            name: "Second", notes: "n",
            exercises: [
                RoutineExercise(
                    exerciseID: Fixtures.row.id, supersetGroup: 2, restSeconds: 75,
                    sets: [SetTemplate(kind: .warmup, target: fullTarget), SetTemplate()]),
                RoutineExercise(exerciseID: Fixtures.bench.id),
            ],
            sortIndex: 1, updatedAt: date),
        Routine(name: "First", sortIndex: 0, updatedAt: date),
    ]

    static let snapshot = BackupSnapshot(
        exportedAt: Fixtures.now, exercises: [Fixtures.squat, customExercise, Fixtures.bench, Fixtures.row],
        routines: routines, workouts: [bareWorkout, fullWorkout, unfinishedWorkout], programRuns: runs,
        activeWorkout: ActiveWorkoutState(
            workout: unfinishedWorkout,
            rest: RestTimer(setID: UUID(), startedAt: date, endsAt: date.addingTimeInterval(90.5))),
        settings: AppSettings(
            unit: .lb, defaultRestSeconds: 95, weightIncrement: 1.25, barWeight: Weight(35, .lb),
            plates: [Weight(45, .lb), Weight(2.5, .lb), Weight(10, .kg)]))
}
