import Domain
import Foundation
import Session
import Synchronization
import TestSupport

/// A clock that moves only when told to.
final class TestClock: Clock, Sendable {
    typealias Instant = ContinuousClock.Instant

    private struct Sleeper {
        var deadline: Instant
        var continuation: CheckedContinuation<Void, any Error>
    }
    private struct State {
        var now = ContinuousClock.now
        var sleepers: [UUID: Sleeper] = [:]
        var started = 0
        var waiters: [(count: Int, continuation: CheckedContinuation<Void, Never>)] = []
    }
    private let state = Mutex(State())

    var now: Instant { state.withLock { $0.now } }
    var minimumResolution: Duration { .nanoseconds(1) }
    var sleeping: Int { state.withLock { $0.sleepers.count } }

    func sleep(until deadline: Instant, tolerance: Duration?) async throws {
        let id = UUID()
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, any Error>) in
                state.withLock { state in
                    // Checked under the lock, so a cancellation cannot slip in before registering.
                    if Task.isCancelled {
                        continuation.resume(throwing: CancellationError())
                    } else {
                        state.sleepers[id] = Sleeper(deadline: deadline, continuation: continuation)
                    }
                    state.started += 1
                    state.waiters.removeAll { waiter in
                        guard waiter.count <= state.started else { return false }
                        waiter.continuation.resume()
                        return true
                    }
                }
            }
        } onCancel: {
            let sleeper = state.withLock { $0.sleepers.removeValue(forKey: id) }
            sleeper?.continuation.resume(throwing: CancellationError())
        }
    }

    /// Waits until `sleep` has been called this many times in total.
    func waitForSleeps(_ count: Int) async {
        await withCheckedContinuation { continuation in
            state.withLock { state in
                if state.started >= count { continuation.resume() } else { state.waiters.append((count, continuation)) }
            }
        }
    }

    func advance(by duration: Duration) {
        state.withLock { state in
            state.now += duration
            for (id, sleeper) in state.sleepers where sleeper.deadline <= state.now {
                state.sleepers[id] = nil
                sleeper.continuation.resume()
            }
        }
    }
}

/// Wall-clock time for `now`.
final class TestTime: Sendable {
    private let date = Mutex(Fixtures.now)
    var now: Date { date.withLock { $0 } }
    func advance(_ seconds: TimeInterval) { date.withLock { $0 += seconds } }
}

struct TestFailure: LocalizedError { var errorDescription: String? { "disk full" } }

/// Everything observable from outside, in order.
final class EventLog: Sendable {
    enum Event: Hashable, Sendable {
        case saveBegan, saved(ActiveWorkoutState?), saveFailed, finishBegan, finished, finishFailed
        case alert(RestTimer), alertCancelled, activity(ActiveWorkoutState?), onFinished(UUID)
    }
    private struct State {
        var events: [Event] = []
        var waiters: [(test: @Sendable ([Event]) -> Bool, continuation: CheckedContinuation<Void, Never>)] = []
    }
    private let state = Mutex(State())

    var events: [Event] { state.withLock { $0.events } }
    var saves: [ActiveWorkoutState?] {
        events.compactMap { if case .saved(let state) = $0 { .some(state) } else { nil } }
    }
    var alerts: [Event] {
        events.filter { event in
            switch event {
            case .alert, .alertCancelled: true
            default: false
            }
        }
    }
    var activities: [ActiveWorkoutState?] {
        events.compactMap { if case .activity(let state) = $0 { .some(state) } else { nil } }
    }

    func add(_ event: Event) {
        state.withLock { state in
            state.events.append(event)
            let events = state.events
            state.waiters.removeAll { waiter in
                guard waiter.test(events) else { return false }
                waiter.continuation.resume()
                return true
            }
        }
    }

    func wait(until test: @escaping @Sendable ([Event]) -> Bool) async {
        await withCheckedContinuation { continuation in
            state.withLock { state in
                if test(state.events) { continuation.resume() } else { state.waiters.append((test, continuation)) }
            }
        }
    }

    func waitForSaves(_ count: Int) async {
        await wait { $0.count { if case .saved = $0 { true } else { false } } >= count }
    }
}

/// Blocks callers while closed.
final class Gate: Sendable {
    private struct State {
        var isOpen = true
        var waiting: [CheckedContinuation<Void, Never>] = []
    }
    private let state = Mutex(State())

    func close() { state.withLock { $0.isOpen = false } }
    func open() {
        state.withLock { state in
            state.isOpen = true
            state.waiting.forEach { $0.resume() }
            state.waiting = []
        }
    }
    func pass() async {
        await withCheckedContinuation { continuation in
            state.withLock { state in
                if state.isOpen { continuation.resume() } else { state.waiting.append(continuation) }
            }
        }
    }
}

/// Adds failures, pauses and a log to the in-memory workouts.
final class ScriptedWorkouts: WorkoutRepository {
    struct Failures: Sendable {
        var save = false, finish = false, load = false, history = false
    }
    let base: any WorkoutRepository
    let log: EventLog
    let failures = Mutex(Failures())
    let saveGate = Gate()
    let finishGate = Gate()
    let historyGate = Gate()
    private let writesRunning = Atomic<Int>(0)
    let mostWritesAtOnce = Mutex(0)

    init(base: any WorkoutRepository, log: EventLog) {
        self.base = base
        self.log = log
    }

    func fail(_ change: @Sendable (inout Failures) -> Void) { failures.withLock { change(&$0) } }

    private func writing<T>(_ body: () async throws -> T) async rethrows -> T {
        let running = writesRunning.add(1, ordering: .sequentiallyConsistent).newValue
        mostWritesAtOnce.withLock { $0 = max($0, running) }
        defer { writesRunning.subtract(1, ordering: .sequentiallyConsistent) }
        return try await body()
    }

    func observeCompleted() -> AsyncStream<[WorkoutSummary]> { base.observeCompleted() }
    func workout(id: UUID) async throws -> Workout? { try await base.workout(id: id) }
    func save(_ workout: Workout) async throws { try await base.save(workout) }
    func delete(id: UUID) async throws { try await base.delete(id: id) }

    func history(exerciseID: UUID, limit: Int?) async throws -> [ExerciseSession] {
        await historyGate.pass()
        if failures.withLock({ $0.history }) { throw TestFailure() }
        return try await base.history(exerciseID: exerciseID, limit: limit)
    }
    func loadActive() async throws -> ActiveWorkoutState? {
        if failures.withLock({ $0.load }) { throw TestFailure() }
        return try await base.loadActive()
    }
    func saveActive(_ state: ActiveWorkoutState?) async throws {
        try await writing {
            log.add(.saveBegan)
            await saveGate.pass()
            if failures.withLock({ $0.save }) {
                log.add(.saveFailed)
                throw TestFailure()
            }
            try await base.saveActive(state)
            log.add(.saved(state))
        }
    }
    func finish(_ workout: Workout, updatedRun: ProgramRun?) async throws {
        try await writing {
            log.add(.finishBegan)
            await finishGate.pass()
            if failures.withLock({ $0.finish }) {
                log.add(.finishFailed)
                throw TestFailure()
            }
            try await base.finish(workout, updatedRun: updatedRun)
            log.add(.finished)
        }
    }
}

struct LoggingAlerts: RestAlerting {
    let log: EventLog
    func schedule(_ rest: RestTimer) async { log.add(.alert(rest)) }
    func cancel() async { log.add(.alertCancelled) }
}

struct LoggingActivity: ActivityPresenting {
    let log: EventLog
    func update(_ state: ActiveWorkoutState?) async { log.add(.activity(state)) }
}

@MainActor
struct Harness {
    let memory: InMemoryStore
    let log = EventLog()
    let clock = TestClock()
    let time = TestTime()
    let workouts: ScriptedWorkouts
    let store: ActiveWorkoutStore

    init(
        _ contents: InMemoryStore.Contents = .catalog,
        records: @escaping SessionDependencies.Records = { _, _, _ in [] },
        advance: @escaping SessionDependencies.Advance = { run, _ in (run, []) }
    ) {
        memory = InMemoryStore(contents)
        workouts = ScriptedWorkouts(base: memory.workouts, log: log)
        store = ActiveWorkoutStore(
            SessionDependencies(
                workouts: workouts, exercises: memory.exercises, programs: memory.programs,
                settings: memory.settings, alerts: LoggingAlerts(log: log), activity: LoggingActivity(log: log),
                now: { [time] in time.now }, clock: clock, records: records, advance: advance,
                onFinished: { [log] in log.add(.onFinished($0.id)) }))
    }

    var exercises: [WorkoutExercise] { store.state?.workout.exercises ?? [] }
    var onDisk: ActiveWorkoutState? { memory.snapshot.active }
    func set(_ exercise: Int, _ set: Int) -> SetEntry { exercises[exercise].sets[set] }
    func toggle(_ exercise: Int, _ set: Int) throws { try store.toggleSet(id: self.set(exercise, set).id) }
}

extension InMemoryStore.Contents {
    static var catalog: Self {
        var contents = Self()
        contents.exercises = Fixtures.exercises
        return contents
    }
    static func with(_ workouts: [Workout] = [], runs: [ProgramRun] = [], active: ActiveWorkoutState? = nil) -> Self {
        var contents = catalog
        contents.workouts = workouts
        contents.runs = runs
        contents.active = active
        return contents
    }
}

func target(_ reps: RepRange? = nil, _ kilograms: Double? = nil) -> SetTarget {
    SetTarget(reps: reps, weight: kilograms.map(Weight.init(kilograms:)))
}

/// A routine whose sets are all 5 reps at 50 kg, sharing one superset group if asked.
func routine(_ exercises: [(Exercise, sets: Int)], superset: Bool = false, rest: Int = 90) -> Routine {
    Routine(
        name: "Test",
        exercises: exercises.map { exercise, sets in
            RoutineExercise(
                exerciseID: exercise.id, supersetGroup: superset ? 1 : nil, restSeconds: rest,
                sets: (0..<sets).map { _ in SetTemplate(target: target(RepRange(5), 50)) })
        },
        updatedAt: Fixtures.now)
}
