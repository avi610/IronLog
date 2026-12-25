import Backup
import Domain
import Foundation
import Persistence
import Programs
import Session
import Synchronization
import Testing

/// The real storage, session, progression and record code working together on a file.
@MainActor
@Suite("Workout flow on real storage")
struct WorkoutFlowTests {
    private final class TestClock: Sendable {
        private let date = Mutex(Date(timeIntervalSince1970: 1_768_500_000))
        var now: Date { date.withLock { $0 } }
        func advance(by seconds: TimeInterval) { date.withLock { $0 += seconds } }
    }

    private let clock = TestClock()
    private let folder = FileManager.default.temporaryDirectory.appending(path: "IronLogFlow-\(UUID().uuidString)")

    /// A fresh app launch on the same file.
    private func launch() async throws -> (store: LocalStore, session: ActiveWorkoutStore) {
        let store = try await LocalStore.open(at: folder.appending(path: "IronLog.store"), measurementSystem: .metric)
        let session = ActiveWorkoutStore(SessionDependencies(
            workouts: store.workouts, exercises: store.exercises, programs: store.programs,
            settings: store.settings, now: { [clock] in clock.now }))
        return (store, session)
    }

    private func activeRun(in store: LocalStore) async throws -> ProgramRun {
        var runs = store.programs.observeRuns().makeAsyncIterator()
        return try #require(await runs.next()?.first { $0.status == .active })
    }

    private func checkAll(_ session: ActiveWorkoutStore) throws {
        for set in session.state?.workout.exercises.flatMap(\.sets) ?? [] where !set.isCompleted {
            clock.advance(by: 60)
            try session.toggleSet(id: set.id)
        }
    }

    private func plannedKilograms(_ exerciseID: UUID, in store: LocalStore) async throws -> Double? {
        let plan = ProgressionEngine.plan(try await activeRun(in: store), settings: .defaults(for: .kg))
        return plan.exercises.first { $0.exerciseID == exerciseID }?.sets.first?.weight?.kilograms
    }

    private func startProgram(in store: LocalStore) async throws {
        let weights = [
            BuiltInExerciseID.backSquat: 100.0, BuiltInExerciseID.benchPress: 80, BuiltInExerciseID.barbellRow: 60,
            BuiltInExerciseID.overheadPress: 45, BuiltInExerciseID.deadlift: 120,
        ].mapValues { Weight(kilograms: $0) }
        try await store.programs.save(BuiltInPrograms.makeRun(
            definition: BuiltInPrograms.fiveByFive, startingWeights: weights, unit: .kg, startedAt: clock.now))
    }

    @Test("5×5 raises the next session's weights and reports records, across a relaunch mid-workout")
    func programSurvivesRelaunch() async throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        do {
            let (store, session) = try await launch()
            try await startProgram(in: store)
            try await session.start(.program(ProgressionEngine.plan(activeRun(in: store), settings: .defaults(for: .kg))))
            let first = try #require(session.state?.workout.exercises.first?.sets.first)
            try session.toggleSet(id: first.id)
            await session.flush()
        }

        let (store, session) = try await launch()
        #expect(session.state == nil)
        await session.restore()
        #expect(session.state?.workout.exercises.flatMap(\.sets).count { $0.isCompleted } == 1)
        #expect(session.state?.rest != nil)

        try checkAll(session)
        let firstResult = try await session.finish()
        #expect(firstResult.records.isEmpty, "The first session is the baseline")
        #expect(firstResult.programChanges.count == 3)
        #expect(firstResult.volumeKilograms == 25 * (100 + 80 + 60))
        #expect(try await store.workouts.loadActive() == nil)

        // Workout B comes next. It shares the squat with workout A.
        #expect(try await plannedKilograms(BuiltInExerciseID.backSquat, in: store) == 102.5)
        #expect(try await plannedKilograms(BuiltInExerciseID.deadlift, in: store) == 120)
        clock.advance(by: 2 * 86_400)
        try await session.start(.program(ProgressionEngine.plan(activeRun(in: store), settings: .defaults(for: .kg))))
        try checkAll(session)
        let second = try await session.finish()
        #expect(Set(second.records.map(\.exerciseID)) == [BuiltInExerciseID.backSquat])
        #expect(Set(second.records.map(\.kind)) == [.heaviestWeight, .estimatedOneRepMax])
        #expect(try await plannedKilograms(BuiltInExerciseID.backSquat, in: store) == 105)
        #expect(try await plannedKilograms(BuiltInExerciseID.benchPress, in: store) == 82.5)

        var history = store.workouts.observeCompleted().makeAsyncIterator()
        #expect(await history.next()?.map(\.name) == ["Workout B", "Workout A"])
    }

    @Test("An exercise listed twice reports each kind of record once")
    func repeatedExercise() async throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let (_, session) = try await launch()
        func routine(_ weights: [Double]) -> Routine {
            Routine(name: "Bench twice", exercises: weights.map { weight in
                RoutineExercise(exerciseID: BuiltInExerciseID.benchPress, sets: [
                    SetTemplate(target: SetTarget(reps: RepRange(5), weight: Weight(kilograms: weight)))
                ])
            }, updatedAt: clock.now)
        }
        try await session.start(.routine(routine([80])))
        try checkAll(session)
        _ = try await session.finish()

        clock.advance(by: 86_400)
        try await session.start(.routine(routine([85, 90])))
        let heaviest = session.state?.workout.exercises.last?.sets.first?.id
        try checkAll(session)
        let records = try await session.finish().records
        #expect(records.count == 2)
        #expect(records.allSatisfy { $0.setID == heaviest })
    }

    @Test("A real backup is valid and restores identically", arguments: BuiltInPrograms.all)
    func backup(program: ProgramDefinition) async throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let (store, session) = try await launch()
        let weights = Dictionary(
            program.days.flatMap(\.slots).map { ($0.exerciseID, Weight(kilograms: 60)) }, uniquingKeysWith: { first, _ in first })
        try await store.programs.save(BuiltInPrograms.makeRun(
            definition: program, startingWeights: weights, unit: .kg, startedAt: clock.now))
        for _ in 0..<2 {
            try await session.start(.program(ProgressionEngine.plan(activeRun(in: store), settings: .defaults(for: .kg))))
            try checkAll(session)
            _ = try await session.finish()
            clock.advance(by: 86_400)
        }
        // Repeating an old workout, still in progress, must not reuse its IDs.
        var snapshot = try await store.backup.exportSnapshot()
        try await session.start(.repeating(try #require(snapshot.workouts.first)))
        await session.flush()

        snapshot = try await store.backup.exportSnapshot()
        let decoded = try BackupCodec.decode(BackupCodec.encode(snapshot))
        #expect(BackupValidator.validate(decoded).problems == [])

        let other = try await LocalStore.inMemory()
        try await other.backup.replaceAll(with: decoded)
        var restored = try await other.backup.exportSnapshot()
        restored.exportedAt = decoded.exportedAt
        #expect(restored == decoded)
    }

    @Test("A discarded workout leaves history and the program unchanged")
    func discard() async throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let (store, session) = try await launch()
        try await startProgram(in: store)
        let before = try await activeRun(in: store)
        try await session.start(.program(ProgressionEngine.plan(before, settings: .defaults(for: .kg))))
        try checkAll(session)
        try await session.discard()

        let (reopened, relaunched) = try await launch()
        await relaunched.restore()
        #expect(relaunched.state == nil)
        #expect(try await activeRun(in: reopened) == before)
        var history = reopened.workouts.observeCompleted().makeAsyncIterator()
        #expect(await history.next() == [])
    }
}
