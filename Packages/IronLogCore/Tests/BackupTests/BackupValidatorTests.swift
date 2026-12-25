import Domain
import Foundation
import Testing
import TestSupport

@testable import Backup

@Suite struct BackupValidatorTests {
    private func problems(_ change: (inout BackupSnapshot) -> Void) -> [BackupProblem] {
        var snapshot = Sample.full()
        change(&snapshot)
        return BackupValidator.validate(snapshot).problems
    }

    @Test("A good backup has no problems and correct counts")
    func valid() {
        let report = BackupValidator.validate(Sample.full())
        #expect(report.problems == [])
        #expect(report.isValid)
        #expect(report.summary.exercises == 5)
        #expect(report.summary.customExercises == 0)
        #expect(report.summary.routines == 1)
        #expect(report.summary.workouts == 12)
        #expect(report.summary.completedSets == 72)
        #expect(report.summary.programRuns == 2)
        #expect(report.summary.hasActiveWorkout)
    }

    @Test("An empty backup is valid")
    func empty() {
        let snapshot = BackupSnapshot(
            exportedAt: Fixtures.now, exercises: [], routines: [], workouts: [], programRuns: [], activeWorkout: nil,
            settings: .defaults(for: .kg))
        #expect(BackupValidator.validate(snapshot).isValid)
    }

    typealias Change = @Sendable (inout BackupSnapshot) -> Void

    @Test("Duplicate IDs", arguments: [
        { $0.exercises.append($0.exercises[0]) },
        { $0.routines.append(Routine(id: $0.routines[0].id, name: "Copy", updatedAt: Fixtures.now)) },
        { $0.routines[0].exercises.append(RoutineExercise(id: $0.routines[0].exercises[0].id, exerciseID: Fixtures.row.id)) },
        { $0.routines[0].exercises[0].sets.append($0.routines[0].exercises[0].sets[0]) },
        { $0.workouts.append(Workout(id: $0.workouts[0].id, name: "Copy", startedAt: Fixtures.now, endedAt: Fixtures.now)) },
        { $0.activeWorkout?.workout = Workout(id: $0.workouts[0].id, name: "Copy", startedAt: Fixtures.now) },
        { $0.workouts[1].exercises.append(WorkoutExercise(id: $0.workouts[0].exercises[0].id, exerciseID: Fixtures.row.id)) },
        { $0.workouts[1].exercises[0].sets.append($0.workouts[0].exercises[0].sets[0]) },
        { $0.programRuns[1] = ProgramRun(id: $0.programRuns[0].id, definition: $0.programRuns[1].definition, startedAt: Fixtures.now, slotStates: [], status: .ended) },
        { $0.programRuns[0].definition.days.append(ProgramDay(id: $0.programRuns[0].definition.days[0].id, name: "B", slots: [])) },
        { $0.programRuns[0].definition.days[0].slots.append($0.programRuns[0].definition.days[0].slots[0]) },
        { $0.programRuns[0].slotStates.append($0.programRuns[0].slotStates[0]) },
    ] as [Change])
    func duplicates(change: Change) {
        #expect(problems(change).map(\.kind) == [.duplicateID])
    }

    @Test("Two runs of the same program may share its definition")
    func sharedDefinition() {
        #expect(problems { snapshot in
            snapshot.programRuns[1].definition = snapshot.programRuns[0].definition
        } == [])
    }

    @Test("Missing exercises", arguments: [
        { $0.routines[0].exercises[0].exerciseID = UUID() },
        { $0.workouts[0].exercises[0].exerciseID = UUID() },
        { $0.activeWorkout?.workout.exercises[0].exerciseID = UUID() },
        { $0.programRuns[0].definition.days[0].slots[0].exerciseID = UUID() },
    ] as [Change])
    func missingExercises(change: Change) {
        #expect(problems(change).map(\.kind) == [.missingExercise])
    }

    @Test("Negative and non-finite numbers", arguments: [
        { $0.workouts[0].exercises[0].sets[0].weight = Weight(kilograms: -1) },
        { $0.workouts[0].exercises[0].sets[0].weight = Weight(kilograms: .nan) },
        { $0.workouts[0].exercises[0].sets[0].reps = -5 },
        { $0.workouts[0].exercises[0].sets[0].duration = .infinity },
        { $0.workouts[0].exercises[0].sets[0].rpe = -1 },
        { $0.workouts[0].exercises[0].sets[0].target = SetTarget(weight: Weight(kilograms: -1)) },
        { $0.workouts[0].exercises[0].restSeconds = -1 },
        { $0.activeWorkout?.workout.exercises[0].sets[0].duration = -1 },
        { $0.routines[0].exercises[0].restSeconds = -1 },
        { $0.routines[0].exercises[0].sets[0].target.duration = -1 },
        { $0.routines[0].exercises[0].sets[0].target.rpe = .nan },
        { $0.routines[0].exercises[0].sets[0].target.reps?.min = -1 },
        { $0.routines[0].exercises[0].sets[0].target.reps?.min = 20 },
        { $0.settings.defaultRestSeconds = -1 },
        { $0.settings.weightIncrement = -.infinity },
        { $0.settings.barWeight = Weight(kilograms: -20) },
        { $0.settings.plates[0] = Weight(kilograms: .nan) },
        { $0.programRuns[0].week = -1 },
        { $0.programRuns[0].dayIndex = -1 },
        { $0.programRuns[0].slotStates[0].weight = Weight(kilograms: .nan) },
        { $0.programRuns[0].slotStates[0].consecutiveFailures = -1 },
        { $0.programRuns[0].definition.days[0].slots[0].restSeconds = -1 },
        { $0.programRuns[0].definition.days[0].slots[0].rule = .linear(sets: 5, reps: 5, incrementKg: 2.5, failuresBeforeDeload: 3, deloadFactor: .nan) },
        { $0.programRuns[0].definition.days[0].slots[0].rule = .doubleProgression(sets: -1, reps: RepRange(5), incrementKg: 2.5) },
        { $0.programRuns[0].definition.days[0].slots[0].rule = .percentage(weeks: [[], [PercentSet(-0.5, reps: 5)]], cycleIncrementKg: 5) },
    ] as [Change])
    func numbers(change: Change) {
        #expect(problems(change).map(\.kind) == [.invalidNumber])
    }

    @Test("Ends before starts", arguments: [
        { $0.workouts[0].endedAt = $0.workouts[0].startedAt.addingTimeInterval(-1) },
        { $0.activeWorkout?.rest?.endsAt = .distantPast },
    ] as [Change])
    func endsBeforeStart(change: Change) {
        #expect(problems(change).map(\.kind) == [.endsBeforeStart])
    }

    @Test("A workout may end the moment it starts")
    func zeroLength() {
        #expect(problems { $0.workouts[0].endedAt = $0.workouts[0].startedAt } == [])
    }

    @Test("History needs end times; the workout in progress does not")
    func unfinished() {
        #expect(problems { $0.workouts[0].endedAt = nil }.map(\.kind) == [.unfinishedWorkout])
    }

    @Test("Only one program may be active")
    func activePrograms() {
        #expect(problems { $0.programRuns[1].status = .active }.map(\.kind) == [.multipleActivePrograms])
        #expect(problems { $0.programRuns[1].status = .paused } == [])
    }

    @Test("All problems are reported, with readable messages")
    func everything() {
        let found = problems { snapshot in
            snapshot.settings.defaultRestSeconds = -30
            snapshot.exercises.append(snapshot.exercises[0])
            snapshot.workouts[0].exercises[1].sets[2].reps = -8
            snapshot.workouts[0].endedAt = nil
            snapshot.programRuns[1].status = .active
        }
        #expect(found.map(\.message) == [
            "Settings has a negative default rest (-30).",
            "2 exercise entries share the same ID: “Bench Press”.",
            "Workout “Push Day” (2026-01-13), exercise 2, set 3 has a negative number of reps (-8).",
            "Workout “Push Day” (2026-01-13) is in the history but has no end time.",
            "2 programs are active, but only one can be: “Mixed”, “Mixed”.",
        ])
    }
}
