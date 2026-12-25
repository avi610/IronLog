import Domain
import Foundation
import TestSupport
import Testing
@testable import ExercisePicker

@MainActor
struct BrowserTests {
    @Test func loadingUntilTheFirstValue() {
        let browser = ExerciseBrowser(repository: InMemoryStore().exercises)
        browser.query = "bench"
        #expect(browser.content == .loading)
        browser.receive([])
        browser.query = ""
        #expect(browser.content == .empty)
    }

    @Test func filtersCombineWithEachOtherAndSearch() {
        let browser = makeBrowser()
        browser.muscle = .chest
        #expect(browser.visible.allSatisfy { $0.primaryMuscle == .chest } && !browser.visible.isEmpty)
        browser.equipment = .cable
        #expect(Set(browser.visible.map(\.name)) == ["Cable Chest Fly", "Low-to-High Cable Fly"])
        #expect(browser.names(for: "low") == ["Low-to-High Cable Fly"])
        #expect(browser.names(for: "squat") == [])
        #expect(browser.content == .noMatches)
        #expect(browser.filtersHideMatches, "Clearing the filters would find squats")
        #expect(browser.names(for: "xyz") == [])
        #expect(!browser.filtersHideMatches)
        browser.query = "squat"
        browser.clearFilters()
        #expect(browser.visible.first?.name == "Back Squat")
    }

    @Test func groupsByMuscleInBodyOrderAndAlphabetically() throws {
        let browser = makeBrowser(grouping: .muscle)
        guard case .sections(let byMuscle) = browser.content else { Issue.record("No sections"); return }
        #expect(byMuscle.map(\.title) == Muscle.allCases.map(\.displayName))
        #expect(byMuscle.flatMap(\.exercises).count == 160)

        browser.receive(Catalog.exercises + [
            Exercise(name: "Élan Row", primaryMuscle: .lats, equipment: .other),
            Exercise(name: "21s", primaryMuscle: .biceps, equipment: .barbell),
        ])
        browser.grouping = .alphabetical
        guard case .sections(let letters) = browser.content else { Issue.record("No sections"); return }
        #expect(letters.first?.title == "#")
        #expect(letters.first { $0.title == "E" }?.exercises.contains { $0.name == "Élan Row" } == true)
        #expect(Set(letters.map(\.id)).count == letters.count)
    }

    @Test func archivedExercisesAreHiddenUntilAskedFor() {
        var bench = Fixtures.bench
        bench.isArchived = true
        let browser = makeBrowser([bench, Fixtures.squat])
        #expect(browser.visible == [Fixtures.squat])
        #expect(browser.names(for: "bench") == [])
        #expect(browser.content == .noMatches)
        #expect(browser.hiddenArchivedCount == 1)
        #expect(browser.exercise(id: bench.id) == bench, "Old data still needs its name")

        browser.showsArchived = true
        #expect(browser.visible == [bench])
        #expect(browser.hiddenArchivedCount == 0)
    }

    @Test func followsTheRepository() async throws {
        let store = InMemoryStore(Fixtures.sampleContents)
        let browser = ExerciseBrowser(repository: store.exercises)
        let task = Task { await browser.observe() }
        defer { task.cancel() }
        try await until { browser.all.count == 5 }
        try await store.exercises.removeOrArchive(id: Fixtures.bench.id)
        try await until { browser.visible.count == 4 }
        #expect(browser.all.count == 5)
    }

    @Test func removalArchivesUsedExercisesAndDeletesUnusedOnes() async throws {
        let unused = Exercise(name: "Unused", primaryMuscle: .abs, equipment: .other, isCustom: true)
        var contents = Fixtures.sampleContents
        contents.exercises.append(unused)
        let store = InMemoryStore(contents)
        let archiver = ExerciseArchiver(repository: store.exercises)
        await archiver.remove(unused)
        await archiver.remove(Fixtures.bench)
        #expect(!store.snapshot.exercises.contains { $0.id == unused.id })
        let archived = try #require(store.snapshot.exercises.first { $0.id == Fixtures.bench.id })
        #expect(archived.isArchived)
        await archiver.restore(archived)
        #expect(store.snapshot.exercises.first { $0.id == Fixtures.bench.id } == Fixtures.bench)
        #expect(archiver.failure == nil)
    }

    @Test func failedArchivingIsReported() async {
        let archiver = ExerciseArchiver(repository: FailingRepository())
        await archiver.remove(Fixtures.bench)
        #expect(archiver.failure == .init(title: "Couldn't archive the exercise", message: "The disk is full."))
        #expect(!archiver.isWorking)
        await archiver.restore(Fixtures.bench)
        #expect(archiver.failure?.title == "Couldn't restore the exercise")
    }

    /// Lets other main-actor work run until the condition holds.
    private func until(_ condition: () -> Bool) async throws {
        for _ in 0..<100_000 where !condition() { await Task.yield() }
        try #require(condition())
    }
}
