import Domain

/// Saves the active workout one write at a time, always with the newest state.
@MainActor
final class ActiveStateWriter {
    enum Timing { case now, afterPause }

    static let pause = Duration.milliseconds(300)

    private let workouts: any WorkoutRepository
    private let clock: any Clock<Duration>
    /// Called after every write, with the error if it failed.
    private let report: (Error?) -> Void

    /// The newest state that is not known to be stored. Kept after a failure so it can be retried.
    private var unsaved: ActiveWorkoutState?
    private var revision = 0
    private var revisionInFlight: Int?
    private var isRequested = false
    private var writing: Task<Void, Never>?
    private var pausing: Task<Void, Never>?

    init(workouts: any WorkoutRepository, clock: any Clock<Duration>, report: @escaping (Error?) -> Void) {
        self.workouts = workouts
        self.clock = clock
        self.report = report
    }

    func save(_ state: ActiveWorkoutState, _ timing: Timing) {
        unsaved = state
        revision += 1
        pausing?.cancel()
        pausing = nil
        switch timing {
        case .now:
            write()
        case .afterPause:
            pausing = Task { [clock] in
                try? await clock.sleep(for: Self.pause)
                // Cancelled means a newer save, a flush or the end of the workout took over.
                guard !Task.isCancelled else { return }
                self.pausing = nil
                self.write()
            }
        }
    }

    /// Writes anything unsaved without waiting for the pause, and returns once no write is running.
    func flush() async {
        pausing?.cancel()
        pausing = nil
        if unsaved != nil, revisionInFlight != revision { write() }
        await waitForWrites()
    }

    func waitForWrites() async {
        await writing?.value
    }

    /// Drops unsaved state once the workout is over, so nothing can write it again.
    func forget() {
        pausing?.cancel()
        pausing = nil
        unsaved = nil
        isRequested = false
    }

    private func write() {
        isRequested = true
        guard writing == nil else { return }
        writing = Task {
            while self.isRequested, let state = self.unsaved {
                self.isRequested = false
                await self.store(state)
            }
            self.writing = nil
        }
    }

    private func store(_ state: ActiveWorkoutState) async {
        let attempt = revision
        revisionInFlight = attempt
        defer { revisionInFlight = nil }
        do {
            try await workouts.saveActive(state)
            if revision == attempt { unsaved = nil }
            report(nil)
        } catch {
            report(error)
        }
    }
}

/// Runs side effects one after another, in the order they were added.
@MainActor
final class EffectQueue {
    private var last: Task<Void, Never>?

    func add(_ effect: @escaping @Sendable () async -> Void) {
        last = Task { [last] in
            await last?.value
            await effect()
        }
    }

    func waitUntilIdle() async {
        await last?.value
    }
}
