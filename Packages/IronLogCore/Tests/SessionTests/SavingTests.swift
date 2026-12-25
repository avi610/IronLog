import Domain
import Foundation
import Session
import Testing
import TestSupport

/// The core promise: a workout in progress is never lost, and a closed one never comes back.
@MainActor
@Suite("Saving, finishing and discarding")
struct SavingTests {
    let one = WorkoutStart.routine(routine([(Fixtures.bench, sets: 3)]))

    @Test func startIsOnDiskWhenItReturns() async throws {
        let h = Harness()
        try await h.store.start(one)
        #expect(h.onDisk != nil)
        #expect(h.onDisk == h.store.state)
    }

    @Test func checksSaveWithoutThePause() async throws {
        let h = Harness()
        try await h.store.start(one)
        try h.toggle(0, 0)
        await h.log.waitForSaves(2)
        #expect(h.onDisk == h.store.state)
        #expect(h.clock.sleeping == 0)
    }

    @Test func typingSavesOnceAfterThePause() async throws {
        let h = Harness()
        try await h.store.start(one)
        let id = h.set(0, 0).id
        h.store.updateSet(id: id) { $0.reps = 6 }
        await h.clock.waitForSleeps(1)
        h.clock.advance(by: .milliseconds(200))
        h.store.updateSet(id: id) { $0.reps = 7 }
        await h.clock.waitForSleeps(2)
        h.clock.advance(by: .milliseconds(299))
        #expect(h.clock.sleeping == 1)
        #expect(h.log.saves.count == 1)
        h.clock.advance(by: .milliseconds(1))
        await h.log.waitForSaves(2)
        #expect(h.log.saves.count == 2)
        #expect(h.onDisk?.workout.exercises[0].sets[0].reps == 7)
    }

    @Test func aCheckCarriesPendingTypingWithIt() async throws {
        let h = Harness()
        try await h.store.start(one)
        h.store.updateSet(id: h.set(0, 0).id) { $0.reps = 9 }
        try h.toggle(0, 1)
        await h.log.waitForSaves(2)
        #expect(h.onDisk == h.store.state)
        await h.clock.waitForSleeps(1)
        h.clock.advance(by: .seconds(1))
        await h.store.flush()
        #expect(h.log.saves.count == 2)
    }

    @Test func flushWritesPendingTypingAndNothingElse() async throws {
        let h = Harness()
        try await h.store.start(one)
        await h.store.flush()
        #expect(h.log.saves.count == 1)
        h.store.updateSet(id: h.set(0, 0).id) { $0.reps = 9 }
        await h.store.flush()
        #expect(h.log.saves.count == 2)
        #expect(h.onDisk == h.store.state)
    }

    @Test func writesNeverOverlapAndEndWithTheNewestState() async throws {
        let h = Harness()
        try await h.store.start(one)
        h.workouts.saveGate.close()
        try h.toggle(0, 0)
        await h.log.wait { $0.count { $0 == .saveBegan } == 2 }
        try h.toggle(0, 1)
        h.store.removeSet(id: h.set(0, 2).id)
        // Gives an overlapping write every chance to begin.
        for _ in 0..<50 { await Task.yield() }
        h.workouts.saveGate.open()
        await h.store.flush()
        #expect(h.workouts.mostWritesAtOnce.withLock { $0 } == 1)
        #expect(h.onDisk == h.store.state)
        // The two changes made during the slow write were saved together.
        #expect(h.log.saves.count == 3)
    }

    @Test func failedSaveKeepsTheWorkoutAndRetriesOnTheNextChange() async throws {
        let h = Harness()
        try await h.store.start(one)
        h.workouts.fail { $0.save = true }
        try h.toggle(0, 0)
        await h.store.flush()
        #expect(h.store.lastError == .saveFailed("disk full"))
        #expect(h.set(0, 0).isCompleted)
        #expect(h.onDisk?.workout.exercises[0].sets[0].isCompleted == false)

        h.workouts.fail { $0.save = false }
        try h.toggle(0, 1)
        await h.store.flush()
        #expect(h.store.lastError == nil)
        #expect(h.onDisk == h.store.state)
    }

    @Test func changeMadeDuringAFailingSaveIsStillSaved() async throws {
        let h = Harness()
        try await h.store.start(one)
        h.workouts.fail { $0.save = true }
        h.workouts.saveGate.close()
        try h.toggle(0, 0)
        await h.log.wait { $0.count { $0 == .saveBegan } == 2 }
        try h.toggle(0, 1)
        h.workouts.saveGate.open()
        await h.log.wait { $0.contains(.saveFailed) }
        h.workouts.fail { $0.save = false }
        await h.store.flush()
        #expect(h.onDisk == h.store.state)
        #expect(h.store.lastError == nil)
    }

    @Test func flushRetriesAFailedSave() async throws {
        let h = Harness()
        h.workouts.fail { $0.save = true }
        try await h.store.start(one)
        #expect(h.store.lastError == .saveFailed("disk full"))
        #expect(h.store.state != nil)
        h.workouts.fail { $0.save = false }
        await h.store.flush()
        #expect(h.onDisk == h.store.state)
        #expect(h.store.lastError == nil)
    }

    // MARK: Closing while a save is pending

    @Test(arguments: 0..<20)
    func pendingSaveCannotReviveAFinishedWorkout(_: Int) async throws {
        let h = Harness()
        try await h.store.start(one)
        try h.toggle(0, 0)
        h.store.updateSet(id: h.set(0, 0).id) { $0.reps = 12 }
        await h.clock.waitForSleeps(1)
        // The pause ends at the same moment as Finish is tapped.
        h.clock.advance(by: .milliseconds(300))
        let result = try await h.store.finish()
        h.clock.advance(by: .seconds(5))
        await h.store.flush()
        #expect(h.onDisk == nil)
        #expect(h.store.state == nil)
        #expect(h.log.saves.last??.workout.endedAt == nil)
        #expect(result.workout.exercises[0].sets.map(\.reps) == [12])
        #expect(h.memory.snapshot.workouts == [result.workout])
    }

    @Test(arguments: 0..<20)
    func pendingSaveCannotReviveADiscardedWorkout(_: Int) async throws {
        let h = Harness()
        try await h.store.start(one)
        h.store.updateSet(id: h.set(0, 0).id) { $0.reps = 12 }
        await h.clock.waitForSleeps(1)
        h.clock.advance(by: .milliseconds(300))
        try await h.store.discard()
        h.clock.advance(by: .seconds(5))
        await h.store.flush()
        #expect(h.onDisk == nil)
        #expect(h.store.state == nil)
        #expect(h.log.saves.last == .some(nil))
        #expect(h.memory.snapshot.workouts.isEmpty)
    }

    @Test func finishWaitsForAWriteThatIsAlreadyRunning() async throws {
        let h = Harness()
        try await h.store.start(one)
        h.workouts.saveGate.close()
        try h.toggle(0, 0)
        await h.log.wait { $0.count { $0 == .saveBegan } == 2 }
        async let result = h.store.finish()
        while !h.store.isClosing { await Task.yield() }
        for _ in 0..<50 { await Task.yield() }
        #expect(!h.log.events.contains(.finishBegan))
        h.workouts.saveGate.open()
        _ = try await result
        await h.store.flush()
        #expect(h.workouts.mostWritesAtOnce.withLock { $0 } == 1)
        #expect(h.onDisk == nil)
    }

    @Test func flushDuringFinishDoesNotWrite() async throws {
        let h = Harness()
        try await h.store.start(one)
        try h.toggle(0, 0)
        await h.store.flush()
        // An unsaved change exists while finishing, because its save failed.
        h.workouts.fail { $0.save = true }
        h.store.addSet(to: h.exercises[0].id)
        await h.store.flush()
        h.workouts.finishGate.close()
        async let result = h.store.finish()
        await h.log.wait { $0.contains(.finishBegan) }
        h.workouts.fail { $0.save = false }
        async let flushed: Void = h.store.flush()
        for _ in 0..<50 { await Task.yield() }
        h.workouts.finishGate.open()
        _ = try await result
        await flushed
        #expect(h.onDisk == nil)
        #expect(h.workouts.mostWritesAtOnce.withLock { $0 } == 1)
        #expect(h.store.lastError == nil)
    }

    @Test func editsAreRefusedWhileFinishing() async throws {
        let h = Harness()
        try await h.store.start(one)
        try h.toggle(0, 0)
        let before = h.store.state
        h.workouts.finishGate.close()
        async let result = h.store.finish()
        await h.log.wait { $0.contains(.finishBegan) }
        h.store.updateSet(id: h.set(0, 0).id) { $0.reps = 1 }
        #expect(h.store.state == before)
        #expect(throws: SessionError.closing) { try h.toggle(0, 1) }
        h.workouts.finishGate.open()
        _ = try await result
        #expect(!h.store.isClosing)
    }

    @Test func failedFinishLeavesEverythingAsItWas() async throws {
        let h = Harness()
        try await h.store.start(one)
        try h.toggle(0, 0)
        h.store.updateSet(id: h.set(0, 0).id) { $0.reps = 11 }
        let before = h.store.state
        await h.store.flush()
        let effects = h.log.alerts.count
        h.workouts.fail { $0.finish = true }
        await #expect(throws: SessionError.saveFailed("disk full")) { try await h.store.finish() }
        await h.store.flush()
        #expect(h.store.state == before)
        #expect(h.onDisk == before)
        #expect(h.log.alerts.count == effects)
        #expect(!h.log.activities.contains(nil))
        #expect(!h.log.events.contains { if case .onFinished = $0 { true } else { false } })

        // Still editable, and can be finished later.
        h.workouts.fail { $0.finish = false }
        try h.toggle(0, 1)
        let result = try await h.store.finish()
        #expect(result.completedSetCount == 2)
    }

    @Test func typingJustBeforeAFailedFinishIsOnDisk() async throws {
        let h = Harness()
        try await h.store.start(one)
        try h.toggle(0, 0)
        h.store.updateSet(id: h.set(0, 0).id) { $0.reps = 11 }
        h.workouts.fail { $0.finish = true }
        await #expect(throws: SessionError.self) { try await h.store.finish() }
        #expect(h.onDisk?.workout.exercises[0].sets[0].reps == 11)
    }

    @Test func failedDiscardLeavesTheWorkoutActive() async throws {
        let h = Harness()
        try await h.store.start(one)
        h.workouts.fail { $0.save = true }
        await #expect(throws: SessionError.saveFailed("disk full")) { try await h.store.discard() }
        #expect(h.store.state != nil)
        #expect(h.onDisk != nil)
        h.workouts.fail { $0.save = false }
        try h.toggle(0, 0)
        await h.store.flush()
        #expect(h.onDisk == h.store.state)
    }

    @Test func finishSurvivesCancellationOfItsCaller() async throws {
        let h = Harness()
        try await h.store.start(one)
        try h.toggle(0, 0)
        h.workouts.finishGate.close()
        let tap = Task { try await h.store.finish() }
        await h.log.wait { $0.contains(.finishBegan) }
        tap.cancel()
        h.workouts.finishGate.open()
        _ = try await tap.value
        #expect(h.store.state == nil)
        #expect(h.memory.snapshot.workouts.count == 1)
    }

    @Test func finishingTwiceStoresOnce() async throws {
        let h = Harness()
        try await h.store.start(one)
        try h.toggle(0, 0)
        let first = Task { try await h.store.finish() }
        let second = Task { try await h.store.finish() }
        let results = [await first.result, await second.result]
        #expect(results.count { (try? $0.get()) != nil } == 1)
        #expect(h.log.events.count { $0 == .finished } == 1)
        #expect(h.memory.snapshot.workouts.count == 1)
    }

    @Test func exercisesAddedToAWorkoutThatFinishedGoNowhere() async throws {
        let h = Harness()
        try await h.store.start(one)
        try h.toggle(0, 0)
        h.workouts.finishGate.close()
        async let result = h.store.finish()
        await h.log.wait { $0.contains(.finishBegan) }
        async let added: Void = h.store.addExercises([Fixtures.squat.id])
        for _ in 0..<50 { await Task.yield() }
        h.workouts.finishGate.open()
        _ = try await result
        await added
        await h.store.flush()
        #expect(h.store.state == nil)
        #expect(h.onDisk == nil)
    }
}

@MainActor
@Suite("Starting and restoring")
struct RestoringTests {
    let one = WorkoutStart.routine(routine([(Fixtures.bench, sets: 2)]))

    private func saved(restEndsIn seconds: TimeInterval) -> ActiveWorkoutState {
        let set = Fixtures.completedSet(80, x: 5)
        let end = Fixtures.now.addingTimeInterval(seconds)
        return ActiveWorkoutState(
            workout: Workout(
                name: "Saved", startedAt: Fixtures.daysAgo(0.01),
                exercises: [WorkoutExercise(exerciseID: Fixtures.bench.id, sets: [set, SetEntry(reps: 5)])]),
            rest: RestTimer(setID: set.id, startedAt: end.addingTimeInterval(-120), endsAt: end))
    }

    @Test func runningRestIsRescheduled() async throws {
        let state = saved(restEndsIn: 30)
        let h = Harness(.with([Fixtures.workout(daysAgo: 3, exercises: [
            WorkoutExercise(exerciseID: Fixtures.bench.id, sets: [Fixtures.completedSet(75, x: 5)])
        ])], active: state))
        await h.store.restore()
        await h.store.flush()
        #expect(h.store.state == state)
        #expect(h.log.events == [.alert(try #require(state.rest)), .activity(state)])
        #expect(h.store.previous[h.set(0, 0).id]?.weight == Weight(kilograms: 75))
    }

    @Test(arguments: [-30.0, 0])
    func expiredRestIsDropped(endsIn: Double) async throws {
        let h = Harness(.with(active: saved(restEndsIn: endsIn)))
        await h.store.restore()
        await h.store.flush()
        #expect(h.store.state != nil)
        #expect(h.store.state?.rest == nil)
        #expect(h.onDisk == h.store.state)
        #expect(h.log.alerts.isEmpty)
    }

    @Test func restoringTwiceKeepsEdits() async throws {
        let h = Harness(.with(active: saved(restEndsIn: 30)))
        await h.store.restore()
        try h.toggle(0, 1)
        let edited = h.store.state
        await h.store.restore()
        #expect(h.store.state == edited)
    }

    @Test func nothingSavedClearsLeftoverSurfaces() async {
        let h = Harness()
        await h.store.restore()
        await h.store.flush()
        #expect(h.store.state == nil)
        #expect(h.store.lastError == nil)
        #expect(h.log.events == [.alertCancelled, .activity(nil)])
    }

    @Test func unreadableWorkoutIsNotOverwritten() async throws {
        let state = saved(restEndsIn: 30)
        let h = Harness(.with(active: state))
        h.workouts.fail { $0.load = true }
        await h.store.restore()
        #expect(h.store.lastError == .loadFailed("disk full"))
        await #expect(throws: SessionError.loadFailed("disk full")) { try await h.store.start(one) }
        #expect(h.onDisk == state)

        h.workouts.fail { $0.load = false }
        await h.store.restore()
        #expect(h.store.state == state)
        #expect(h.store.lastError == nil)
    }

    @Test func unreadableWorkoutCanBeDiscarded() async throws {
        let h = Harness(.with(active: saved(restEndsIn: 30)))
        h.workouts.fail { $0.load = true }
        await h.store.restore()
        try await h.store.discard()
        #expect(h.onDisk == nil)
        #expect(h.store.lastError == nil)
    }

    @Test func startWhileActiveThrows() async throws {
        let h = Harness()
        try await h.store.start(one)
        let first = h.store.state
        await #expect(throws: SessionError.alreadyActive) { try await h.store.start(.empty(name: "Other")) }
        #expect(h.store.state == first)
    }

    @Test func startBeforeRestoreFindsTheSavedWorkout() async throws {
        let state = saved(restEndsIn: 30)
        let h = Harness(.with(active: state))
        await #expect(throws: SessionError.alreadyActive) { try await h.store.start(one) }
        #expect(h.store.state == state)
        #expect(h.onDisk == state)
    }

    @Test func simultaneousStartsKeepExactlyOne() async throws {
        let h = Harness()
        let a = Task { try await h.store.start(.empty(name: "A")) }
        let b = Task { try await h.store.start(.empty(name: "B")) }
        let results = [await a.result, await b.result]
        #expect(results.count { (try? $0.get()) != nil } == 1)
        #expect(h.log.saves.count == 1)
        #expect(h.onDisk == h.store.state)
    }

    @Test func missingHistoryDoesNotBlockAWorkout() async throws {
        let h = Harness()
        h.workouts.fail { $0.history = true }
        try await h.store.start(one)
        #expect(h.exercises.count == 1)
        #expect(h.store.lastError == .historyUnavailable("disk full"))
        h.store.dismissError()
        #expect(h.store.lastError == nil)
    }
}
