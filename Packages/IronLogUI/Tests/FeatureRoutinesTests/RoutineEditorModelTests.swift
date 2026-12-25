import DesignSystem
import Domain
import Foundation
import TestSupport
import Testing
@testable import FeatureRoutines

@MainActor
struct RoutineEditorModelTests {
    private let store: InMemoryStore
    private let flaky: FlakyRoutines
    private let later = Fixtures.now.addingTimeInterval(60)

    init() {
        var contents = InMemoryStore.Contents()
        contents.exercises = Fixtures.exercises
        store = InMemoryStore(contents)
        flaky = FlakyRoutines(store.routines)
        flaky.isFailing = false
    }

    private func editor(_ routine: Routine?, unit: WeightUnit = .kg) -> RoutineEditorModel {
        RoutineEditorModel(
            routine: routine, newSortIndex: 3, catalog: Fixtures.exercises.byID, settings: .defaults(for: unit),
            routines: flaky, exercises: store.exercises, now: { later })
    }

    private func type(_ digits: [Int], into field: RoutineEditorModel.Field, of model: RoutineEditorModel) throws {
        model.setFocus(field)
        for digit in digits {
            var entry = try #require(model.entry)
            entry.insert(digit: digit)
            model.update(entry)
        }
    }

    @Test func undoneChangesDoNotCount() {
        let model = editor(routine())
        #expect(!model.hasChanges)
        model.draft.name += "!"
        #expect(model.hasChanges)
        model.draft.name.removeLast()
        #expect(!model.hasChanges)
        model.draft.addSet(to: model.draft.exercises[0].id)
        #expect(model.hasChanges)
    }

    @Test func newRoutineHasNoChangesUntilEdited() {
        let model = editor(nil)
        #expect(!model.hasChanges)
        model.add([Fixtures.bench.id])
        #expect(model.hasChanges)
    }

    @Test func openingANumberChangesNothing() {
        // 80 kg is 176.3698 lb, which the pad shows rounded.
        let model = editor(routine(), unit: .lb)
        let exercise = model.draft.exercises[0]
        model.setFocus(.set(exercise: exercise.id, set: exercise.sets[1].id, column: .weight))
        if let entry = model.entry { model.update(entry) }
        #expect(!model.hasChanges)
    }

    @Test func typedNumbersReachTheDraft() async throws {
        let model = editor(routine())
        let exercise = model.draft.exercises[0]
        let set = exercise.sets[1].id
        try type([1, 0], into: .set(exercise: exercise.id, set: set, column: .minReps), of: model)
        try type([1, 2], into: .set(exercise: exercise.id, set: set, column: .maxReps), of: model)
        try type([8, 5], into: .set(exercise: exercise.id, set: set, column: .weight), of: model)
        try type([1, 3, 0], into: .rest(exercise: exercise.id), of: model)
        #expect(await model.save())

        let saved = try #require(store.snapshot.routines.first?.exercises.first)
        #expect(saved.sets[1].target == SetTarget(reps: RepRange(10, 12), weight: Weight(85, .kg), rpe: 8))
        #expect(saved.restSeconds == 90)
    }

    @Test func weightsUseTheSettingsUnitAndStep() throws {
        let model = editor(nil, unit: .lb)
        model.add([Fixtures.bench.id])
        let exercise = model.draft.exercises[0]
        model.setFocus(.set(exercise: exercise.id, set: exercise.sets[0].id, column: .weight))
        var entry = try #require(model.entry)
        entry.increase()
        model.update(entry)
        #expect(model.draft.exercises[0].sets[0].weight == Weight(5, .lb))
    }

    @Test func nextVisitsEveryNumberInOrder() {
        let model = editor(nil)
        model.add([Fixtures.bench.id, Fixtures.plank.id])
        let bench = model.draft.exercises[0], plank = model.draft.exercises[1]
        let expected: [RoutineEditorModel.Field] = [
            .set(exercise: bench.id, set: bench.sets[0].id, column: .weight),
            .set(exercise: bench.id, set: bench.sets[0].id, column: .minReps),
            .set(exercise: bench.id, set: bench.sets[0].id, column: .maxReps),
            .rest(exercise: bench.id),
            .set(exercise: plank.id, set: plank.sets[0].id, column: .weight),
            .set(exercise: plank.id, set: plank.sets[0].id, column: .duration),
            .rest(exercise: plank.id),
        ]
        var visited: [RoutineEditorModel.Field] = []
        model.setFocus(expected[0])
        while let field = model.focus, visited.count < 20 {
            visited.append(field)
            model.setFocus(model.nextField)
        }
        #expect(visited == expected)
    }

    @Test func removingTheFocusedSetClosesThePad() {
        let model = editor(routine())
        let exercise = model.draft.exercises[0]
        model.setFocus(.set(exercise: exercise.id, set: exercise.sets[0].id, column: .weight))
        model.remove(set: exercise.sets[1].id, from: exercise.id)
        #expect(model.entry != nil)
        model.remove(set: exercise.sets[0].id, from: exercise.id)
        #expect(model.focus == nil)
        #expect(model.entry == nil)
    }

    @Test func problemsShowOnlyAfterTryingToSave() async {
        let model = editor(nil)
        #expect(model.visibleProblem == nil)
        #expect(await model.save() == false)
        #expect(model.visibleProblem == .noName)
        model.draft.name = "Legs"
        #expect(model.visibleProblem == .noExercises)
        model.add([Fixtures.squat.id])
        #expect(model.visibleProblem == nil)
        #expect(store.snapshot.routines.isEmpty)
    }

    @Test func aNewRoutineGoesLastWithDefaultRest() async throws {
        let model = editor(nil)
        model.draft.name = "Legs"
        model.add([Fixtures.squat.id])
        #expect(await model.save())
        let saved = try #require(store.snapshot.routines.first)
        #expect(saved.sortIndex == 3)
        #expect(saved.updatedAt == later)
        #expect(saved.exercises.first?.restSeconds == 120)
    }

    @Test func aFailedSaveKeepsTheDraft() async {
        flaky.isFailing = true
        let model = editor(routine())
        model.draft.name = "Renamed"
        #expect(await model.save() == false)
        #expect(model.saveError == "Storage is full.")
        #expect(model.draft.name == "Renamed")
        #expect(model.hasChanges)
        #expect(!model.isSaving)

        flaky.isFailing = false
        #expect(await model.save())
        #expect(model.saveError == nil)
        #expect(store.snapshot.routines.map(\.name) == ["Renamed"])
    }

    @Test func learnsNamesOfExercisesCreatedWhileEditing() async throws {
        let model = editor(nil)
        let observing = Task { await model.observe() }
        defer { observing.cancel() }
        let new = Exercise(name: "Sandbag hold", primaryMuscle: .fullBody, equipment: .other, metric: .duration, isCustom: true)
        model.add([new.id])
        try await store.exercises.save(new)
        #expect(await eventually { model.name(of: new.id) == "Sandbag hold" })
        #expect(model.columns(for: model.draft.exercises[0]) == [.weight, .duration])
    }

    @Test func repeatedExercisesAreToldApartWhenSpoken() {
        let model = editor(nil)
        model.add([Fixtures.bench.id, Fixtures.row.id, Fixtures.bench.id])
        #expect(model.draft.exercises.map(model.spokenName) == ["Bench Press 1", "Barbell Row", "Bench Press 2"])
    }
}
