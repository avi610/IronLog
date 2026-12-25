import Domain
import Foundation
import TestSupport

enum Sample {
    /// A valid backup using every kind of record, with fractional dates.
    static func full() -> BackupSnapshot {
        let now = Fixtures.now.addingTimeInterval(0.25)
        var contents = Fixtures.sampleContents
        contents.workouts[0].exercises[0].sets[0].completedAt = Fixtures.daysAgo(2).addingTimeInterval(0.125)
        return BackupSnapshot(
            exportedAt: now, exercises: contents.exercises, routines: contents.routines, workouts: contents.workouts,
            programRuns: [run(.active), run(.ended)],
            activeWorkout: ActiveWorkoutState(
                workout: Workout(
                    name: "Now", startedAt: now,
                    exercises: [WorkoutExercise(exerciseID: Fixtures.plank.id, sets: [SetEntry(duration: 60, rpe: 8.5)])]),
                rest: RestTimer(setID: UUID(), startedAt: now, endsAt: now.addingTimeInterval(90))),
            settings: .defaults(for: .lb))
    }

    static func run(_ status: ProgramStatus) -> ProgramRun {
        let rules: [ProgressionRule] = [
            .linear(sets: 5, reps: 5, incrementKg: 2.5, failuresBeforeDeload: 3, deloadFactor: 0.9),
            .doubleProgression(sets: 3, reps: RepRange(8, 12), incrementKg: 2.5),
            .percentage(weeks: [[PercentSet(0.65, reps: 5), PercentSet(0.85, reps: 5, isAMRAP: true)]], cycleIncrementKg: 5),
        ]
        let slots = rules.map { ProgramSlot(id: UUID(), exerciseID: Fixtures.squat.id, rule: $0) }
        return ProgramRun(
            definition: ProgramDefinition(
                id: UUID(), name: "Mixed", summary: "", weeksPerCycle: 1,
                days: [ProgramDay(id: UUID(), name: "Day A", slots: slots)]),
            startedAt: Fixtures.daysAgo(30), slotStates: slots.map { SlotState(slotID: $0.id, weight: Weight(100, .kg)) },
            status: status)
    }
}
