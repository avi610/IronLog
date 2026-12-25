import Domain
import Foundation
import Session
import TestSupport
import Testing

@testable import FeatureWorkout

struct SetTextTests {
    private var assisted: Exercise {
        Exercise(name: "Assisted Pull-Up", primaryMuscle: .lats, equipment: .machine, loadKind: .assisted)
    }

    @Test func markersNumberSetsWithoutCountingWarmUps() {
        let sets = [SetKind.warmup, .working, .drop, .working, .failure].map { SetEntry(kind: $0) }
        #expect(sets.indices.map { SetText.marker(at: $0, in: sets) } == ["W", "1", "D", "3", "F"])
        #expect(sets.indices.map { SetText.spokenName(at: $0, in: sets) } == [
            "Warm-up set 1", "Set 1", "Set 2, drop set", "Set 3", "Set 4, to failure",
        ])
    }

    @Test func columnsSuitTheExercise() {
        #expect(SetText.column(.weight, for: Fixtures.bench, unit: .lb) == "lb")
        #expect(SetText.column(.weight, for: Fixtures.pullUp, unit: .kg) == "+kg")
        #expect(SetText.column(.weight, for: assisted, unit: .kg) == "−kg")
        #expect(WorkoutLayout.fields(for: Fixtures.bench) == [.weight, .reps])
        #expect(WorkoutLayout.fields(for: Fixtures.plank) == [.weight, .duration])
    }

    @Test func previousResultsReadLikeTheColumns() {
        let twenty = Weight(20, .kg)
        #expect(SetText.previous(SetEntry(weight: twenty, reps: 6), exercise: Fixtures.bench, unit: .kg) == "20 × 6")
        #expect(SetText.previous(SetEntry(weight: twenty, reps: 6), exercise: Fixtures.pullUp, unit: .kg) == "+20 × 6")
        #expect(SetText.previous(SetEntry(weight: twenty, reps: 6), exercise: assisted, unit: .kg) == "−20 × 6")
        #expect(SetText.previous(SetEntry(reps: 1), exercise: Fixtures.pullUp, unit: .kg) == "1 rep")
        #expect(SetText.previous(SetEntry(duration: 90), exercise: Fixtures.plank, unit: .kg) == "1:30")
        #expect(SetText.previous(SetEntry(weight: twenty), exercise: Fixtures.bench, unit: .kg) == nil)
        #expect(SetText.previous(nil, exercise: Fixtures.bench, unit: .kg) == nil)
    }

    @Test func targetsShowOnlyWhatPrefillCannot() {
        #expect(SetText.target(SetTarget(reps: RepRange(5, 8))) == "5–8 reps")
        #expect(SetText.target(SetTarget(reps: RepRange(5), isAMRAP: true)) == "5+ reps")
        #expect(SetText.target(SetTarget(reps: RepRange(5))) == nil)
    }

    @Test func clockShowsHoursOnlyWhenNeededAndCountsDownToZero() {
        #expect([-5, 45, 725, 3725].map(Clock.text) == ["0:00", "0:45", "12:05", "1:02:05"])
        let rest = RestTimer(setID: UUID(), startedAt: Fixtures.now, endsAt: Fixtures.now.addingTimeInterval(90))
        #expect([0, 0.5, 1, 89.5, 90, 200].map { Clock.secondsLeft(of: rest, at: Fixtures.now.addingTimeInterval($0)) }
            == [90, 90, 89, 1, 0, 0])
    }

    @Test func summaryGroupsRecordsAndDescribesProgramChanges() {
        let (bench, squat) = (Fixtures.bench.id, Fixtures.squat.id)
        func change(_ id: UUID, _ from: Double, _ to: Double, _ reason: ProgressionChange.Reason) -> ProgressionChange {
            ProgressionChange(slotID: UUID(), exerciseID: id, from: Weight(from, .kg), to: Weight(to, .kg), reason: reason)
        }
        let result = WorkoutSummaryResult(
            workout: Workout(name: "A", startedAt: Fixtures.now), duration: 4_350, volumeKilograms: 2430, completedSetCount: 7,
            records: [
                PersonalRecord(exerciseID: squat, setID: UUID(), kind: .heaviestWeight),
                PersonalRecord(exerciseID: squat, setID: UUID(), kind: .estimatedOneRepMax),
                PersonalRecord(exerciseID: bench, setID: UUID(), kind: .mostRepsAtWeight),
            ],
            programChanges: [
                change(bench, 60, 62.5, .increased), change(squat, 80, 80, .held), change(squat, 100, 90, .deloaded),
            ])
        let content = SummaryContent(result, unit: .kg) { $0 == bench ? "Bench" : "Squat" }

        #expect(content.duration == "1 h 12 min")
        #expect(content.sets == "7")
        #expect(content.volume.hasSuffix("kg"))
        #expect(content.records.map(\.exercise) == ["Squat", "Bench"])
        #expect(content.records.first?.kinds == [.heaviestWeight, .estimatedOneRepMax])
        #expect(content.changes.map(\.text) == ["Up from 60 kg to 62.5 kg", "Stays at 80 kg", "Down from 100 kg to 90 kg"])
    }
}
