import Domain
import Foundation
import Session
import TestSupport
import Testing

@testable import FeatureWorkout

@MainActor
struct WorkoutModelTests {
    // MARK: Typing

    @Test func everyKeyPressReachesTheSessionWithoutPressingDone() async throws {
        let harness = try await Harness([performed(Fixtures.bench)])
        harness.model.focus(harness.field(0, 0, .weight))
        harness.press(1, 0)
        #expect(harness.set(0, 0).weight == Weight(10, .kg))
        harness.press(2)
        #expect(harness.set(0, 0).weight == Weight(102, .kg))
    }

    @Test func typedValuesSurviveEveryWayOfLeavingThePad() async throws {
        let ways: [(String, @MainActor (Harness) async -> Void)] = [
            ("done", { $0.model.closePad() }),
            ("next", { $0.model.focusNext() }),
            ("another field", { $0.model.focus($0.field(0, 1, .reps)) }),
            ("check this set", { $0.model.toggle($0.set(0, 0).id) }),
            ("check another set", { $0.model.toggle($0.set(0, 1).id) }),
            ("remove another set", { $0.session.removeSet(id: $0.set(0, 1).id) }),
            ("add a set", { $0.model.addSet(to: $0.exercises[0].id) }),
        ]
        for (name, leave) in ways {
            let harness = try await Harness([performed(Fixtures.bench, sets: 2)])
            harness.model.focus(harness.field(0, 0, .weight))
            harness.press(9, 5)
            await leave(harness)
            await harness.session.flush()
            #expect(harness.set(0, 0).weight == Weight(95, .kg), "\(name)")
            #expect(harness.store.snapshot.active?.workout.exercises[0].sets[0].weight == Weight(95, .kg), "\(name), saved")
        }
    }

    @Test func openingThePadDoesNotRoundAWeightFromTheOtherUnit() async throws {
        let harness = try await Harness([performed(Fixtures.bench)], unit: .lb)
        harness.model.focus(harness.field(0, 0, .weight))
        harness.model.focusNext()
        #expect(harness.set(0, 0).weight == Weight(80, .kg))
        harness.model.focus(harness.field(0, 0, .weight))
        harness.press(1, 8, 5)
        #expect(harness.set(0, 0).weight == Weight(185, .lb))
    }

    @Test func nextStopsAtTheLastField() async throws {
        let harness = try await Harness([performed(Fixtures.bench)])
        harness.model.focus(harness.field(0, 0, .weight))
        harness.model.focusNext()
        #expect(harness.model.pad?.field == harness.field(0, 0, .reps))
        #expect(harness.model.nextField == nil)
        harness.model.focusNext()
        #expect(harness.model.pad == nil)
    }

    @Test func thePadClosesWhenItsSetIsRemoved() async throws {
        let harness = try await Harness([performed(Fixtures.bench)])
        harness.model.focus(harness.field(0, 0, .weight))
        harness.session.removeSet(id: harness.set(0, 0).id)
        #expect(harness.model.pad == nil)
    }

    // MARK: Checking

    @Test func aSetThatHitItsTargetTakesOneTap() async throws {
        let harness = try await Harness([performed(Fixtures.bench)])
        harness.model.toggle(harness.set(0, 0).id)
        #expect(harness.set(0, 0).isCompleted)
        #expect(harness.model.pad == nil)
        #expect(harness.session.state?.rest != nil)
    }

    @Test func checkingAnEmptySetFocusesWhatIsMissing() async throws {
        let harness = try await Harness([performed(Fixtures.bench, isEmpty: true)])
        let id = harness.set(0, 0).id
        harness.model.toggle(id)
        #expect(harness.model.pad?.field == harness.field(0, 0, .weight))
        harness.press(6, 0)
        harness.model.toggle(id)
        #expect(harness.model.pad?.field == harness.field(0, 0, .reps))
        #expect(!harness.set(0, 0).isCompleted)
        harness.press(8)
        harness.model.toggle(id)
        #expect(harness.set(0, 0).isCompleted)
        #expect(harness.model.pad == nil)
    }

    @Test func checkingAnotherSetKeepsThePadOpen() async throws {
        let harness = try await Harness([performed(Fixtures.bench, sets: 2)])
        harness.model.focus(harness.field(0, 1, .weight))
        harness.model.toggle(harness.set(0, 0).id)
        #expect(harness.model.pad?.field == harness.field(0, 1, .weight))
    }

    // MARK: Editing

    @Test func aNewSetRepeatsTheOneAboveOnlyWithoutAPreviousResult() async throws {
        let first = try await Harness([performed(Fixtures.bench)])
        first.model.addSet(to: first.exercises[0].id)
        #expect(first.set(0, 1).weight == Weight(80, .kg))
        #expect(first.set(0, 1).reps == 5)
        #expect(!first.set(0, 1).isCompleted)

        let history = Fixtures.workout(daysAgo: 3, exercises: [
            WorkoutExercise(exerciseID: Fixtures.bench.id, sets: [
                Fixtures.completedSet(70, x: 9), Fixtures.completedSet(72.5, x: 7),
            ])
        ])
        let second = try await Harness([performed(Fixtures.bench)], history: [history])
        second.model.addSet(to: second.exercises[0].id)
        #expect(second.set(0, 1).weight == Weight(72.5, .kg))
        #expect(second.set(0, 1).reps == 7)
    }

    @Test func aNewSupersetIsBroughtTogether() async throws {
        let harness = try await Harness([performed(Fixtures.bench), performed(Fixtures.squat), performed(Fixtures.row)])
        harness.model.makeSuperset([harness.exercises[0].id, harness.exercises[2].id])
        #expect(harness.exercises.map(\.exerciseID) == [Fixtures.bench, Fixtures.row, Fixtures.squat].map(\.id))
        #expect(WorkoutLayout.blocks(harness.exercises).map(\.exercises.count) == [2, 1])
    }

    @Test func leavingFromTheMiddleKeepsTheRestTogether() async throws {
        let harness = try await Harness([
            performed(Fixtures.bench, group: 1), performed(Fixtures.squat, group: 1), performed(Fixtures.row, group: 1),
        ])
        harness.model.leaveSuperset(harness.exercises[1].id)
        #expect(harness.exercises.map(\.exerciseID) == [Fixtures.bench, Fixtures.row, Fixtures.squat].map(\.id))
        #expect(WorkoutLayout.blocks(harness.exercises).map(\.exercises.count) == [2, 1])
    }

    @Test func addingAndReplacingExercises() async throws {
        let harness = try await Harness([performed(Fixtures.bench)])
        await harness.model.addExercises([Fixtures.squat.id, Fixtures.row.id])
        #expect(harness.exercises.count == 3)
        #expect(harness.model.newExerciseID == harness.exercises[1].id)

        harness.model.focus(harness.field(0, 0, .reps))
        await harness.model.replace(harness.exercises[0].id, with: Fixtures.plank.id)
        #expect(harness.exercises[0].exerciseID == Fixtures.plank.id)
        #expect(harness.model.pad == nil)
    }

    @Test func aBlankNameIsIgnored() async throws {
        let harness = try await Harness([])
        harness.model.rename("  Legs ")
        harness.model.rename("   ")
        #expect(harness.session.state?.workout.name == "Legs")
    }

    // MARK: Ending

    @Test func finishChoicesDependOnWhatIsChecked() async throws {
        let harness = try await Harness([performed(Fixtures.bench, sets: 3)])
        #expect(harness.model.finishStep == .nothingChecked)
        harness.model.toggle(harness.set(0, 0).id)
        #expect(harness.model.finishStep == .confirm(unchecked: 2))
        harness.model.toggle(harness.set(0, 1).id)
        harness.model.toggle(harness.set(0, 2).id)
        #expect(harness.model.finishStep == .finish)
        harness.model.focus(harness.field(0, 1, .reps))
        harness.clear()
        #expect(harness.model.finishStep == .fix(harness.field(0, 1, .reps)))
    }

    @Test func anEmptyWorkoutCanOnlyBeDiscarded() async throws {
        let harness = try await Harness([])
        #expect(harness.model.finishStep == .nothingChecked)
        #expect(await harness.model.discard())
        #expect(harness.session.state == nil)
        #expect(harness.store.snapshot.active == nil)
    }

    @Test func finishingShowsTheSummary() async throws {
        let harness = try await Harness([performed(Fixtures.bench, sets: 2)])
        harness.model.toggle(harness.set(0, 0).id)
        await harness.model.finish()
        #expect(harness.model.summary?.completedSetCount == 1)
        #expect(harness.store.snapshot.workouts.count == 1)
        #expect(harness.model.problem == nil)
    }

    @Test func aFailedFinishKeepsTheWorkoutAndCanBeRetried() async throws {
        let harness = try await Harness([performed(Fixtures.bench)])
        harness.model.toggle(harness.set(0, 0).id)
        harness.workouts.isFailing.withLock { $0 = true }
        await harness.model.finish()
        guard case .finishFailed = harness.model.problem else { return #expect(Bool(false), "no problem shown") }
        #expect(harness.model.summary == nil)
        #expect(harness.session.state != nil)

        harness.workouts.isFailing.withLock { $0 = false }
        await harness.model.finish()
        #expect(harness.model.summary != nil)
        #expect(harness.model.problem == nil)
    }

    @Test func aFailedDiscardDoesNotCloseTheScreen() async throws {
        let harness = try await Harness([performed(Fixtures.bench)])
        harness.workouts.isFailing.withLock { $0 = true }
        #expect(await harness.model.discard() == false)
        guard case .discardFailed = harness.model.problem else { return #expect(Bool(false), "no problem shown") }
        #expect(harness.session.state != nil)
        #expect(!harness.model.isDiscarded)
    }

    @Test func finishingWithAClearedCheckedSetFocusesIt() async throws {
        let harness = try await Harness([performed(Fixtures.bench)])
        harness.model.toggle(harness.set(0, 0).id)
        harness.model.focus(harness.field(0, 0, .reps))
        harness.clear()
        await harness.model.finish()
        #expect(harness.model.pad?.field == harness.field(0, 0, .reps))
        #expect(harness.model.problem == .incompleteSet)
        #expect(harness.session.state != nil)
        harness.press(5)
        #expect(harness.model.problem == nil)
    }
}
