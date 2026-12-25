import Domain
import Foundation
import Observation

/// The only writer of the active workout. Screens and Live Activity buttons all go through it.
///
/// Edits change `state` immediately and are saved in the background, in order. Call `flush()`
/// before the app may be suspended.
@MainActor
@Observable
public final class ActiveWorkoutStore {
    /// `nil` when no workout is in progress.
    public private(set) var state: ActiveWorkoutState?
    /// The last performance of each set, keyed by the ID of the current set.
    public private(set) var previous: [UUID: SetEntry] = [:]
    /// The latest background failure. A failed save clears itself once a save succeeds.
    public private(set) var lastError: SessionError?
    /// True while finishing or discarding. Edits are ignored until it ends.
    public private(set) var isClosing = false

    @ObservationIgnored let dependencies: SessionDependencies
    @ObservationIgnored private(set) var catalog: [UUID: Exercise] = [:]
    /// Checked sets of the last completed performance, by exercise.
    @ObservationIgnored private(set) var lastPerformances: [UUID: [SetEntry]] = [:]

    @ObservationIgnored private let effects = EffectQueue()
    @ObservationIgnored private let finishedEffects = EffectQueue()
    @ObservationIgnored private lazy var writer = ActiveStateWriter(
        workouts: dependencies.workouts, clock: dependencies.clock
    ) { [weak self] error in self?.saveEnded(error) }
    /// The last operation that needed the workout to itself.
    @ObservationIgnored private var exclusive: Task<Void, Never>?

    public init(_ dependencies: SessionDependencies) {
        self.dependencies = dependencies
    }

    // MARK: Lifecycle

    /// Starts and saves a workout. If one is in progress, even one that has not been restored yet,
    /// throws `alreadyActive` and leaves it in `state`.
    public func start(_ source: WorkoutStart) async throws {
        try await exclusively {
            guard self.state == nil else { throw SessionError.alreadyActive }
            if let saved = try await self.loadSaved() {
                await self.adopt(saved)
                throw SessionError.alreadyActive
            }
            var workout = WorkoutRules.workout(from: source, startedAt: self.dependencies.now())
            await self.loadContext(for: workout.exercises.map(\.exerciseID))
            for index in workout.exercises.indices { self.prefill(&workout.exercises[index]) }
            self.commit(ActiveWorkoutState(workout: workout), save: .now)
            await self.writer.waitForWrites()
        }
    }

    /// Loads the saved workout after a launch. Does nothing if one is already in memory.
    /// A failure goes to `lastError` as `loadFailed`.
    public func restore() async {
        _ = try? await exclusively {
            guard self.state == nil else { return }
            do {
                if let saved = try await self.loadSaved() {
                    await self.adopt(saved)
                } else {
                    // Clears anything left on screen if the app was killed just after finishing.
                    self.endPresentation()
                }
            } catch let error as SessionError {
                self.lastError = error
            }
        }
    }

    /// Stores the checked sets as a completed workout. On failure the workout stays active.
    public func finish() async throws -> WorkoutSummaryResult {
        try await exclusively {
            guard let active = self.state else { throw SessionError.noActiveWorkout }
            let workout = try WorkoutRules.finished(active.workout, at: self.dependencies.now(), catalog: self.catalog)
            self.isClosing = true
            defer { self.isClosing = false }

            // Stores the latest edits in case finishing fails, and leaves no write running that
            // could land after `finish` and bring the workout back.
            await self.writer.flush()
            let advanced = await self.advancedRun(for: workout)
            do {
                try await self.dependencies.workouts.finish(workout, updatedRun: advanced?.run)
            } catch {
                throw SessionError.saveFailed(error.localizedDescription)
            }

            let catalog = self.catalog
            self.close()
            self.finishedEffects.add { [onFinished = self.dependencies.onFinished] in await onFinished(workout) }
            return WorkoutSummaryResult(
                workout: workout,
                duration: workout.endedAt?.timeIntervalSince(workout.startedAt) ?? 0,
                volumeKilograms: workout.exercises.reduce(0) { total, performed in
                    guard let exercise = catalog[performed.exerciseID] else { return total }
                    return total + Statistics.volumeKilograms(of: performed, exercise: exercise)
                },
                completedSetCount: workout.exercises.reduce(0) { $0 + $1.sets.count },
                records: await self.records(in: workout, catalog: catalog),
                programChanges: advanced?.changes ?? [])
        }
    }

    /// Deletes the active workout, including a saved one that could not be loaded.
    /// On failure the workout stays active.
    public func discard() async throws {
        try await exclusively {
            self.isClosing = true
            defer { self.isClosing = false }
            await self.writer.flush()
            do {
                try await self.dependencies.workouts.saveActive(nil)
            } catch {
                throw SessionError.saveFailed(error.localizedDescription)
            }
            self.close()
        }
    }

    /// Saves anything pending now, then waits for alerts and the Live Activity to catch up.
    /// Call when the app goes to the background and at the end of an App Intent.
    public func flush() async {
        // While closing, only the closing operation may write.
        if !isClosing { await writer.flush() }
        await exclusive?.value
        if !isClosing { await writer.flush() }
        await effects.waitUntilIdle()
    }

    /// Call after showing `lastError`.
    public func dismissError() {
        lastError = nil
    }

    // MARK: Changing state

    /// Applies an edit to the workout. Ignored when there is none, or while it is closing.
    func edit(save timing: ActiveStateWriter.Timing = .now, _ change: (inout ActiveWorkoutState) -> Void) {
        guard !isClosing, let current = state else { return }
        var next = current
        change(&next)
        if next != current { commit(next, save: timing) }
    }

    /// Runs `body` after every earlier exclusive operation. It is not cancelled with its caller,
    /// so closing a screen cannot interrupt a save halfway.
    func exclusively<Value: Sendable>(
        _ body: @escaping @MainActor () async throws -> Value
    ) async throws -> Value {
        let earlier = exclusive
        let task = Task {
            await earlier?.value
            return try await body()
        }
        exclusive = Task { _ = await task.result }
        return try await task.value
    }

    private func commit(_ next: ActiveWorkoutState, save timing: ActiveStateWriter.Timing) {
        let oldRest = state?.rest
        state = next
        refreshPrevious()
        writer.save(next, timing)
        if next.rest != oldRest { present(rest: next.rest) }
        present(next)
    }

    private func close() {
        writer.forget()
        state = nil
        previous = [:]
        lastPerformances = [:]
        lastError = nil
        endPresentation()
    }

    private func present(rest: RestTimer?) {
        effects.add { [alerts = dependencies.alerts] in
            if let rest { await alerts.schedule(rest) } else { await alerts.cancel() }
        }
    }

    private func present(_ state: ActiveWorkoutState?) {
        effects.add { [activity = dependencies.activity] in await activity.update(state) }
    }

    private func endPresentation() {
        present(rest: nil)
        present(nil)
    }

    private func saveEnded(_ error: Error?) {
        if let error {
            lastError = .saveFailed(error.localizedDescription)
        } else if case .saveFailed = lastError {
            lastError = nil
        }
    }

    // MARK: Loading

    private func loadSaved() async throws -> ActiveWorkoutState? {
        do {
            let saved = try await dependencies.workouts.loadActive()
            if case .loadFailed = lastError { lastError = nil }
            return saved
        } catch {
            throw SessionError.loadFailed(error.localizedDescription)
        }
    }

    private func adopt(_ saved: ActiveWorkoutState) async {
        await loadContext(for: saved.workout.exercises.map(\.exerciseID))
        var restored = saved
        if let rest = saved.rest, rest.endsAt <= dependencies.now() { restored.rest = nil }
        state = restored
        refreshPrevious()
        if restored != saved { writer.save(restored, .now) }
        if let rest = restored.rest { present(rest: rest) }
        present(restored)
    }

    /// Loads exercise details and last performances. Missing history never blocks a workout.
    func loadContext(for exerciseIDs: [UUID]) async {
        if let exercises = await dependencies.exercises.observeAll().current() {
            catalog = Dictionary(exercises.map { ($0.id, $0) }, uniquingKeysWith: { _, last in last })
        }
        for id in Set(exerciseIDs) where lastPerformances[id] == nil {
            do {
                // Editing history can leave a session with nothing checked, so look past the newest.
                let sessions = try await dependencies.workouts.history(exerciseID: id, limit: 10)
                lastPerformances[id] = sessions.lazy
                    .map { $0.performed.sets.filter(\.isCompleted) }
                    .first { !$0.isEmpty } ?? []
            } catch {
                lastError = .historyUnavailable(error.localizedDescription)
            }
        }
    }

    func prefill(_ performed: inout WorkoutExercise) {
        WorkoutRules.prefill(
            &performed, exercise: catalog[performed.exerciseID], last: lastPerformances[performed.exerciseID] ?? [])
    }

    private func refreshPrevious() {
        var matches: [UUID: SetEntry] = [:]
        for performed in state?.workout.exercises ?? [] {
            let last = lastPerformances[performed.exerciseID] ?? []
            matches.merge(WorkoutRules.matches(for: performed.sets, in: last)) { first, _ in first }
        }
        if matches != previous { previous = matches }
    }

    // MARK: Finishing

    private func advancedRun(for workout: Workout) async -> (run: ProgramRun, changes: [ProgressionChange])? {
        guard let runID = workout.programRunID,
            let runs = await dependencies.programs.observeRuns().current(),
            let run = runs.first(where: { $0.id == runID && $0.status == .active })
        else { return nil }
        return dependencies.advance(run, workout)
    }

    private func records(in workout: Workout, catalog: [UUID: Exercise]) async -> [PersonalRecord] {
        var records: [PersonalRecord] = []
        for performed in WorkoutRules.mergedByExercise(workout.exercises) {
            guard let exercise = catalog[performed.exerciseID] else { continue }
            do {
                let earlier = try await dependencies.workouts.history(exerciseID: exercise.id, limit: nil)
                    .filter { $0.workoutID != workout.id && $0.startedAt < workout.startedAt }
                records += dependencies.records(performed, exercise, earlier)
            } catch {
                // The workout is already stored, and records can be derived again later.
                lastError = .historyUnavailable(error.localizedDescription)
            }
        }
        return records
    }
}

extension AsyncStream where Element: Sendable {
    /// The value every repository stream emits on subscription.
    func current() async -> Element? {
        for await value in self { return value }
        return nil
    }
}
