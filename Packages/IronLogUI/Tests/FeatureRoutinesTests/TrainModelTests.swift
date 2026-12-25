import Domain
import Foundation
import Programs
import TestSupport
import Testing
@testable import FeatureRoutines

@MainActor
struct TrainModelTests {
    private func contents(_ routines: [Routine] = [], runs: [ProgramRun] = []) -> InMemoryStore.Contents {
        var contents = InMemoryStore.Contents()
        contents.exercises = Fixtures.exercises
        contents.routines = routines
        contents.runs = runs
        return contents
    }

    private func model(_ store: InMemoryStore, routines: (any RoutineRepository)? = nil, now: Date = Fixtures.now) -> TrainModel {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        return TrainModel(
            routines: routines ?? store.routines, exercises: store.exercises, programs: store.programs,
            settings: store.settings, now: { now }, calendar: calendar)
    }

    private func run(_ status: ProgramStatus) -> ProgramRun {
        var run = BuiltInPrograms.makeRun(
            definition: BuiltInPrograms.fiveByFive, startingWeights: [:], unit: .kg, startedAt: Fixtures.now)
        run.status = status
        return run
    }

    @Test func showsNothingUntilLoaded() async {
        let model = model(InMemoryStore(contents()))
        #expect(!model.isLoaded)
        #expect(model.editor(for: nil) == nil)
        let observing = Task { await model.observe() }
        defer { observing.cancel() }
        #expect(await eventually { model.isLoaded })
        #expect(model.routines == [])
        #expect(model.sessionCard == nil)
    }

    @Test func onlyAnActiveRunHasACard() async throws {
        let paused = run(.paused)
        let store = InMemoryStore(contents(runs: [paused, run(.ended)]))
        let model = model(store)
        let observing = Task { await model.observe() }
        defer { observing.cancel() }
        #expect(await eventually { model.isLoaded })
        #expect(model.nextSession == nil)

        var resumed = paused
        resumed.status = .active
        try await store.programs.save(resumed)
        #expect(await eventually { model.nextSession?.run.id == resumed.id })
        #expect(model.sessionCard?.title == "Workout A")
    }

    @Test func namesArchivedExercises() async {
        var data = contents([routine()])
        for index in data.exercises.indices { data.exercises[index].isArchived = true }
        let model = model(InMemoryStore(data))
        let observing = Task { await model.observe() }
        defer { observing.cancel() }
        #expect(await eventually { model.isLoaded })
        #expect(model.exerciseNames(in: routine()) == "Bench Press")
        #expect(model.name(of: UUID()) == "Unknown exercise")
    }

    @Test func duplicatesGetNewIDsThroughout() async throws {
        let original = routine("Push", groups: [1, 1])
        let store = InMemoryStore(contents([original, routine("Pull", sortIndex: 4)]))
        let model = model(store, now: Fixtures.now.addingTimeInterval(60))
        let observing = Task { await model.observe() }
        defer { observing.cancel() }
        #expect(await eventually { model.isLoaded })

        await model.duplicate(original)
        #expect(await eventually { model.routines?.count == 3 })
        await model.duplicate(original)
        #expect(await eventually { model.routines?.count == 4 })
        #expect(model.routines?.map(\.name) == ["Push", "Pull", "Push copy", "Push copy 2"])

        let copy = try #require(model.routines?[2])
        #expect(copy.sortIndex == 5)
        #expect(copy.updatedAt > original.updatedAt)
        #expect(copy.notes == original.notes)
        #expect(copy.exercises.map(\.supersetGroup) == [1, 1])
        #expect(copy.exercises.map(\.exerciseID) == original.exercises.map(\.exerciseID))
        #expect(copy.exercises.flatMap(\.sets).map(\.target) == original.exercises.flatMap(\.sets).map(\.target))

        func ids(_ routine: Routine) -> Set<UUID> {
            Set([routine.id] + routine.exercises.map(\.id) + routine.exercises.flatMap(\.sets).map(\.id))
        }
        #expect(ids(copy).count == ids(original).count)
        #expect(ids(copy).isDisjoint(with: ids(original)))
    }

    @Test func aFailedDeleteIsShownAndCanBeRetried() async {
        let original = routine("Push")
        let store = InMemoryStore(contents([original]))
        let flaky = FlakyRoutines(store.routines)
        let model = model(store, routines: flaky)
        await model.delete(original)
        #expect(model.failure?.title == "Couldn't delete “Push”")
        #expect(model.failure?.message == "Storage is full.")
        #expect(store.snapshot.routines.count == 1)

        flaky.isFailing = false
        await model.retry()
        #expect(model.failure == nil)
        #expect(store.snapshot.routines.isEmpty)
    }

    @Test func aFailedDuplicateCanBeRetriedOrDismissed() async {
        let store = InMemoryStore(contents())
        let flaky = FlakyRoutines(store.routines)
        let model = model(store, routines: flaky)
        await model.duplicate(routine("Push"))
        #expect(model.failure?.title == "Couldn't duplicate the routine")
        flaky.isFailing = false
        await model.retry()
        #expect(store.snapshot.routines.map(\.name) == ["Push copy"])

        flaky.isFailing = true
        await model.duplicate(routine("Pull"))
        model.dismissFailure()
        #expect(model.failure == nil)
    }

    @Test func reorderStoresTheOrderOrThrows() async throws {
        let routines = ["A", "B", "C"].enumerated().map { routine($1, sortIndex: $0) }
        let store = InMemoryStore(contents(routines))
        let flaky = FlakyRoutines(store.routines)
        let model = model(store, routines: flaky)
        let ids = [routines[2].id, routines[0].id, routines[1].id]
        await #expect(throws: StorageFull.self) { try await model.reorder(ids: ids) }
        flaky.isFailing = false
        try await model.reorder(ids: ids)
        #expect(store.snapshot.routines.sorted { $0.sortIndex < $1.sortIndex }.map(\.name) == ["C", "A", "B"])
    }

    @Test(arguments: [
        (4, "Night"), (5, "Morning"), (11, "Morning"), (12, "Afternoon"), (17, "Evening"), (21, "Evening"), (22, "Night"),
    ])
    func emptyWorkoutsAreNamedByTimeOfDay(hour: Int, name: String) {
        // Fixtures.now is 18:00 UTC.
        let time = Fixtures.now.addingTimeInterval(Double(hour - 18) * 3_600)
        #expect(model(InMemoryStore(), now: time).emptyWorkoutName == "\(name) workout")
    }
}
