import Domain
import Foundation
import TestSupport
import Testing
@testable import ExercisePicker

@MainActor
struct PickerTests {
    private final class Picks { var calls: [[UUID]] = [] }
    private let picks = Picks()

    private func makePicker(_ selection: ExercisePickerView.Selection) -> ExercisePickerModel {
        let model = ExercisePickerModel(
            exercises: InMemoryStore(Fixtures.sampleContents).exercises, selection: selection
        ) { [picks] in picks.calls.append($0) }
        model.browser.receive(Fixtures.exercises)
        return model
    }

    @Test func multipleReturnsTapOrder() {
        let model = makePicker(.multiple)
        for exercise in [Fixtures.squat, Fixtures.bench, Fixtures.plank, Fixtures.row] { model.tap(exercise.id) }
        model.tap(Fixtures.bench.id)
        model.remove(Fixtures.plank.id)
        model.tap(Fixtures.bench.id)
        #expect(model.chosen.map(\.name) == ["Back Squat", "Barbell Row", "Bench Press"])
        #expect(picks.calls.isEmpty)
        model.confirm()
        model.confirm()
        #expect(picks.calls == [[Fixtures.squat.id, Fixtures.row.id, Fixtures.bench.id]])
    }

    @Test func choicesSurviveSearching() {
        let model = makePicker(.multiple)
        model.browser.query = "squat"
        model.tap(Fixtures.squat.id)
        model.browser.query = "bench"
        model.tap(Fixtures.bench.id)
        #expect(model.chosenIDs == [Fixtures.squat.id, Fixtures.bench.id])
    }

    @Test func singlePicksOnceOnTap() {
        let model = makePicker(.single)
        model.tap(Fixtures.squat.id)
        model.tap(Fixtures.bench.id)
        #expect(picks.calls == [[Fixtures.squat.id]])
        #expect(model.isFinished)
    }

    @Test func nothingChosenCannotBeConfirmed() {
        let model = makePicker(.multiple)
        model.confirm()
        #expect(picks.calls.isEmpty && !model.isFinished)
    }

    @Test func deletedExercisesAreNotReturned() {
        let model = makePicker(.multiple)
        model.tap(Fixtures.squat.id)
        model.tap(Fixtures.bench.id)
        model.browser.receive([Fixtures.bench])
        model.confirm()
        #expect(picks.calls == [[Fixtures.bench.id]])
    }

    @Test func createdExerciseIsSelected() {
        let new = Exercise(name: "Zercher Squat", primaryMuscle: .quads, equipment: .barbell, isCustom: true)
        let multiple = makePicker(.multiple)
        multiple.tap(Fixtures.bench.id)
        multiple.browser.query = "zercher"
        multiple.created(new)
        #expect(multiple.chosenIDs == [Fixtures.bench.id, new.id])
        #expect(multiple.browser.query.isEmpty)
        #expect(multiple.browser.visible.contains(new))

        makePicker(.single).created(new)
        #expect(picks.calls == [[new.id]])
    }
}
