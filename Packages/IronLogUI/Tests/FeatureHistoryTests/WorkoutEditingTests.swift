import DesignSystem
import Domain
import Foundation
import TestSupport
import Testing

@testable import FeatureHistory

private let start = Fixtures.daysAgo(3)
private let end = start.addingTimeInterval(3_600)

/// Bench and row as a superset, then planks, with sets 5 minutes apart.
private func makeWorkout() -> Workout {
    func time(_ minutes: Double) -> Date { start.addingTimeInterval(minutes * 60) }
    return Workout(
        name: "Push Day", startedAt: start, endedAt: end, routineID: UUID(), programRunID: UUID(), notes: "Good",
        exercises: [
            WorkoutExercise(
                exerciseID: Fixtures.bench.id, programSlotID: UUID(), supersetGroup: 1,
                sets: [
                    SetEntry(target: SetTarget(reps: RepRange(5)), weight: Weight(81.123, .kg), reps: 5, rpe: 8, completedAt: time(5)),
                    Fixtures.completedSet(80, x: 6, at: time(10)),
                ]),
            WorkoutExercise(exerciseID: Fixtures.row.id, supersetGroup: 1, sets: [Fixtures.completedSet(60, x: 8, at: time(15))]),
            WorkoutExercise(exerciseID: Fixtures.plank.id, sets: [SetEntry(duration: 60, completedAt: time(20))]),
        ])
}

@Suite("Workout draft")
struct WorkoutDraftTests {
    private let workout = makeWorkout()
    private let calendar = FeatureHistoryTests.calendar("UTC")

    private func problems(_ draft: WorkoutDraft) -> [WorkoutDraft.Problem] {
        draft.problems(catalog: catalog, now: Fixtures.now)
    }

    @Test("An untouched draft is unchanged, valid and stored exactly as it was")
    func untouched() {
        let draft = WorkoutDraft(workout)
        #expect(!draft.hasChanges)
        #expect(problems(draft).isEmpty)
        #expect(draft.result() == workout)
    }

    @Test("Renaming changes nothing else, even odd set times")
    func onlyName() {
        var odd = workout
        odd.exercises[0].sets[0].completedAt = Fixtures.daysAgo(100)
        var draft = WorkoutDraft(odd)
        draft.name = "  Bench \n"
        var expected = odd
        expected.name = "Bench"
        #expect(draft.result() == expected)
    }

    @Test("Dates out of order or in the future are rejected")
    func dates() {
        var draft = WorkoutDraft(workout)
        draft.end = start.addingTimeInterval(-1)
        #expect(problems(draft) == [.endsBeforeStart])
        draft.end = start
        #expect(problems(draft).isEmpty)

        draft.end = Fixtures.now.addingTimeInterval(60)
        #expect(problems(draft) == [.endsInFuture])

        draft = WorkoutDraft(workout)
        draft.moveStart(to: Fixtures.now.addingTimeInterval(86_400), calendar: calendar)
        #expect(problems(draft).contains(.startsInFuture))
    }

    @Test("A blank name is rejected")
    func blankName() {
        var draft = WorkoutDraft(workout)
        draft.name = " \n"
        #expect(problems(draft) == [.noName])
    }

    @Test("Sets need reps, or a time for timed exercises")
    func missingValues() {
        var draft = WorkoutDraft(workout)
        let bench = workout.exercises[0].sets[0].id
        let plank = workout.exercises[2].sets[0].id
        draft.updateSet(id: bench) { $0.reps = 0 }
        draft.updateSet(id: plank) { $0.duration = nil; $0.reps = 10 }
        #expect(problems(draft) == [.missingValues(setIDs: [bench, plank])])
        draft.updateSet(id: bench) { $0.reps = 1 }
        draft.updateSet(id: plank) { $0.duration = 1 }
        #expect(problems(draft).isEmpty)
    }

    @Test("A workout must keep a completed set")
    func nothingCompleted() {
        var draft = WorkoutDraft(workout)
        for set in workout.exercises.flatMap(\.sets) { draft.removeSet(id: set.id) }
        #expect(problems(draft) == [.nothingCompleted])

        var unchecked = workout
        unchecked.exercises = [WorkoutExercise(exerciseID: Fixtures.bench.id, sets: [SetEntry(reps: 5)])]
        draft = WorkoutDraft(unchecked)
        #expect(problems(draft) == [.nothingCompleted])
        draft.markDone(setID: unchecked.exercises[0].sets[0].id)
        #expect(problems(draft).isEmpty)
    }

    @Test("Added sets repeat the last one's numbers and are completed during the workout")
    func addSet() throws {
        var draft = WorkoutDraft(workout)
        draft.addSet(to: workout.exercises[0].id)
        let sets = draft.result().exercises[0].sets
        let added = try #require(sets.last)
        #expect(sets.count == 3)
        #expect(added.weight == Weight(80, .kg))
        #expect(added.reps == 6)
        #expect(added.rpe == nil)
        #expect(added.target == nil)
        #expect(Set(sets.map(\.id)).count == 3)
        let time = try #require(added.completedAt)
        #expect(time >= start && time <= end)
    }

    @Test("A set added before the dates changed still ends up inside the workout")
    func addedSetFollowsDates() throws {
        var draft = WorkoutDraft(workout)
        draft.addExercises([Fixtures.squat.id], restSeconds: 90)
        draft.end = start.addingTimeInterval(1_800)
        let result = draft.result()
        #expect(result.exercises.last?.restSeconds == 90)
        #expect(result.exercises.last?.sets.first?.completedAt == start.addingTimeInterval(1_800))
        // The other sets still fit, so they keep their times.
        #expect(result.exercises[0] == workout.exercises[0])
    }

    @Test("Moving to another day moves the end and the sets too")
    func moveDay() {
        var draft = WorkoutDraft(workout)
        let earlier = start.addingTimeInterval(-86_400)
        draft.moveStart(to: earlier, calendar: calendar)
        #expect(draft.end == end.addingTimeInterval(-86_400))
        let times = draft.result().exercises[0].sets.map(\.completedAt)
        #expect(times == [earlier.addingTimeInterval(300), earlier.addingTimeInterval(600)])
    }

    @Test("Moving only the start time keeps the end, and set times that still fit")
    func moveTime() {
        var draft = WorkoutDraft(workout)
        draft.moveStart(to: start.addingTimeInterval(-600), calendar: calendar)
        let result = draft.result()
        #expect(result.endedAt == end)
        #expect(result.exercises == workout.exercises)
    }

    @Test("Shortening a workout keeps every set inside it")
    func shorten() {
        var draft = WorkoutDraft(workout)
        draft.end = start.addingTimeInterval(420)
        let result = draft.result()
        let times = result.exercises.flatMap(\.sets).compactMap(\.completedAt)
        #expect(times.allSatisfy { $0 >= start && $0 <= start.addingTimeInterval(420) })
        #expect(times.first == start.addingTimeInterval(300))
    }

    @Test("Removing one half of a superset ends it; an exercise without sets is dropped")
    func removals() {
        var draft = WorkoutDraft(workout)
        draft.removeExercise(id: workout.exercises[0].id)
        #expect(draft.workout.exercises.map(\.supersetGroup) == [nil, nil])

        draft = WorkoutDraft(workout)
        draft.removeSet(id: workout.exercises[1].sets[0].id)
        #expect(draft.workout.exercises.count == 3)
        let result = draft.result()
        #expect(result.exercises.map(\.exerciseID) == [Fixtures.bench.id, Fixtures.plank.id])
        #expect(result.exercises[0].supersetGroup == nil)
        #expect(result.exercises[0].programSlotID == workout.exercises[0].programSlotID)
    }
}

@Suite("Workout editor")
@MainActor
struct WorkoutEditorTests {
    private let workout = makeWorkout()

    private func editor(
        _ store: InMemoryStore, workouts: (any WorkoutRepository)? = nil, unit: WeightUnit = .kg
    ) -> WorkoutEditor {
        WorkoutEditor(
            workout: workout, catalog: catalog, appSettings: .defaults(for: unit), workouts: workouts ?? store.workouts,
            exercises: store.exercises, settings: store.settings, now: { Fixtures.now })
    }

    @Test("Edits touch storage only when saved")
    func saves() async {
        let store = store(workout)
        let editor = editor(store)
        editor.draft.name = "Changed"
        editor.removeExercise(id: workout.exercises[2].id)
        #expect(store.snapshot.workouts == [workout])
        #expect(await editor.save())
        #expect(store.snapshot.workouts == [editor.draft.result()])
        #expect(store.snapshot.workouts[0].programRunID == workout.programRunID)
    }

    @Test("A failed save keeps the stored workout and the draft, and can be tried again")
    func saveFails() async {
        let store = store(workout)
        let flaky = FlakyWorkouts(store, failing: [.save])
        let editor = editor(store, workouts: flaky)
        editor.draft.name = "Changed"
        #expect(await editor.save() == false)
        #expect(editor.saveError?.contains("The disk is full.") == true)
        #expect(!editor.isSaving)
        #expect(editor.draft.name == "Changed")
        #expect(store.snapshot.workouts == [workout])
        flaky.setFailing([])
        #expect(await editor.save())
        #expect(editor.saveError == nil)
        #expect(store.snapshot.workouts[0].name == "Changed")
    }

    @Test("An invalid draft is never stored, and problems show after the first try")
    func invalid() async {
        let store = store(workout)
        let editor = editor(store)
        editor.draft.name = ""
        #expect(editor.visibleProblems.isEmpty)
        #expect(await editor.save() == false)
        #expect(editor.visibleProblems == [.noName])
        #expect(store.snapshot.workouts == [workout])
        editor.draft.name = "A"
        #expect(editor.visibleProblems.isEmpty)
    }

    @Test("Saving doesn't bring back a deleted workout or overwrite a newer version")
    func changedElsewhere() async throws {
        let store = store(workout)
        let editor = editor(store)
        editor.draft.name = "Mine"
        var newer = workout
        newer.name = "Theirs"
        try await store.workouts.save(newer)
        #expect(await editor.save() == false)
        #expect(store.snapshot.workouts == [newer])

        try await store.workouts.delete(id: workout.id)
        #expect(await editor.save() == false)
        #expect(editor.saveError != nil)
        #expect(store.snapshot.workouts.isEmpty)
    }

    @Test("Opening and stepping through fields never rounds a stored weight")
    func openingKeepsValues() throws {
        let editor = editor(store(workout), unit: .lb)
        editor.open(.init(setID: workout.exercises[0].sets[0].id, value: .weight))
        var visited = 1
        while let next = editor.nextField {
            editor.open(next)
            visited += 1
        }
        #expect(visited == 8)
        #expect(editor.pad?.field == .init(setID: workout.exercises[2].sets[0].id, value: .duration))
        editor.closePad()
        #expect(!editor.draft.hasChanges)
    }

    @Test("Typed weights are read in the settings unit")
    func typing() throws {
        let editor = editor(store(workout), unit: .lb)
        let id = workout.exercises[0].sets[1].id
        editor.open(.init(setID: id, value: .weight))
        var entry = try #require(editor.pad?.entry)
        for digit in [2, 2, 5] { entry.insert(digit: digit) }
        editor.type(entry)
        #expect(editor.draft.set(id: id)?.weight == Weight(225, .lb))

        editor.removeSet(id: id)
        #expect(editor.pad == nil)
    }

    @Test("Added exercises need values before saving")
    func addExercise() async throws {
        let store = store(workout)
        let editor = editor(store)
        editor.addExercises([Fixtures.squat.id, Fixtures.plank.id])
        #expect(await editor.save() == false)
        #expect(store.snapshot.workouts == [workout])
        let added = editor.draft.workout.exercises.suffix(2).map { $0.sets[0].id }
        editor.draft.updateSet(id: added[0]) { $0.reps = 5 }
        editor.draft.updateSet(id: added[1]) { $0.duration = 30 }
        #expect(await editor.save())
        #expect(store.snapshot.workouts[0].exercises.count == 5)
    }
}
