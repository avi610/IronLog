import Domain
import Foundation
import TestSupport
import Testing
@testable import ExercisePicker

@MainActor
struct FormTests {
    private let store = InMemoryStore(Fixtures.sampleContents)

    private func makeForm(
        editing: Exercise? = nil, name: String = "", catalog: [Exercise] = Fixtures.exercises
    ) -> ExerciseFormModel {
        ExerciseFormModel(repository: store.exercises, catalog: catalog, editing: editing, name: name)
    }

    @Test func saysWhatIsMissing() async {
        let form = makeForm(name: "  \n")
        #expect(form.missing == "Add a name, a main muscle and equipment.")
        form.primaryMuscle = .quads
        form.equipment = .barbell
        #expect(form.missing == "Add a name.")
        #expect(await form.save() == nil)
        #expect(store.snapshot.exercises.count == 5)
        form.name = "Zercher Squat"
        #expect(form.canSave)
    }

    @Test func createsACustomExercise() async throws {
        let form = makeForm(name: " Zercher Squat ")
        form.primaryMuscle = .quads
        form.equipment = .barbell
        form.toggleSecondary(.glutes)
        form.toggleSecondary(.abs)
        form.toggleSecondary(.glutes)
        form.metric = .duration
        form.notes = "Use a pad\n"
        let saved = try #require(await form.save())
        #expect(saved == Exercise(
            id: saved.id, name: "Zercher Squat", primaryMuscle: .quads, secondaryMuscles: [.abs], equipment: .barbell,
            metric: .duration, isCustom: true, notes: "Use a pad"))
        #expect(store.snapshot.exercises.contains(saved))
    }

    @Test(arguments: ["Bench Press", "bench press", "Bench-Press ", "BENCHPRESS", "Bénch Press"])
    func warnsAboutADuplicateNameButAllowsIt(name: String) async {
        let form = makeForm(name: name)
        #expect(form.duplicate == .active("Bench Press"))
        form.primaryMuscle = .chest
        form.equipment = .barbell
        #expect(await form.save() != nil)
    }

    @Test func duplicateWarningCoversArchivedButNotItself() {
        var archived = Fixtures.bench
        archived.isArchived = true
        #expect(makeForm(name: "bench press", catalog: [archived]).duplicate == .archived("Bench Press"))
        #expect(makeForm(editing: Fixtures.bench).duplicate == nil)
        #expect(makeForm(name: "").duplicate == nil)
        let symbols = Exercise(name: "🔥", primaryMuscle: .abs, equipment: .other)
        #expect(makeForm(name: "💪", catalog: [symbols]).duplicate == nil)
    }

    @Test func builtInExercisesOnlyChangeNotes() async throws {
        let form = makeForm(editing: Fixtures.bench)
        #expect(form.editsNotesOnly)
        form.name = "Renamed"
        form.primaryMuscle = .abs
        form.choose(.assisted)
        form.notes = "Grip on the rings"
        let saved = try #require(await form.save())
        var expected = Fixtures.bench
        expected.notes = "Grip on the rings"
        #expect(saved == expected)
    }

    @Test func editingKeepsIdentity() async throws {
        let custom = Exercise(name: "Odd Lift", primaryMuscle: .abs, equipment: .other, isCustom: true)
        let form = makeForm(editing: custom)
        #expect(!form.hasChanges)
        form.name = "Odder Lift"
        #expect(form.hasChanges && !form.changesPastWorkouts)
        form.choose(.assisted)
        #expect(form.changesPastWorkouts)
        let saved = try #require(await form.save())
        #expect(saved.id == custom.id && saved.isCustom && saved.name == "Odder Lift" && saved.loadKind == .assisted)
    }

    @Test func bodyweightEquipmentSuggestsHowWeightCountsUntilChosen() {
        let form = makeForm()
        form.equipment = .bodyweight
        #expect(form.loadKind == .bodyweight)
        form.equipment = .barbell
        #expect(form.loadKind == .external)
        form.choose(.assisted)
        form.equipment = .bodyweight
        #expect(form.loadKind == .assisted)
        let existing = makeForm(editing: Fixtures.bench)
        existing.equipment = .bodyweight
        #expect(existing.loadKind == .external)
    }

    @Test func mainMuscleIsNeverAlsoAnotherMuscle() {
        let form = makeForm()
        form.toggleSecondary(.glutes)
        form.primaryMuscle = .glutes
        form.toggleSecondary(.glutes)
        #expect(form.secondaryMuscles.isEmpty)
    }

    @Test func failedSaveKeepsTheFormAndSaysWhy() async {
        let form = ExerciseFormModel(
            repository: FailingRepository(), catalog: [], name: "Zercher Squat", muscle: .quads, equipment: .barbell)
        #expect(await form.save() == nil)
        #expect(form.errorMessage == "The disk is full.")
        #expect(form.name == "Zercher Squat" && form.canSave)
    }
}
