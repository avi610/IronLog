import Domain
import Foundation
import Testing
import TestSupport

@Test("Streams emit the current value, then changes")
func streams() async throws {
    let store = InMemoryStore()
    var updates = store.exercises.observeAll().makeAsyncIterator()
    #expect(await updates.next() == [])
    try await store.exercises.save(Fixtures.bench)
    #expect(await updates.next() == [Fixtures.bench])
}

@Test("Finishing stores the workout and clears the active one")
func finish() async throws {
    let store = InMemoryStore()
    let workout = Fixtures.workout(daysAgo: 0, exercises: [])
    try await store.workouts.saveActive(ActiveWorkoutState(workout: workout))
    try await store.workouts.finish(workout, updatedRun: nil)
    #expect(try await store.workouts.loadActive() == nil)
    #expect(try await store.workouts.workout(id: workout.id) == workout)
}

@Test("Used and built-in exercises are archived; unused custom ones are deleted")
func removal() async throws {
    let store = InMemoryStore(Fixtures.sampleContents)
    let custom = Exercise(name: "Mine", primaryMuscle: .chest, equipment: .other, isCustom: true)
    try await store.exercises.save(custom)
    try await store.exercises.removeOrArchive(id: custom.id)
    try await store.exercises.removeOrArchive(id: Fixtures.bench.id)
    #expect(!store.snapshot.exercises.contains { $0.id == custom.id })
    #expect(store.snapshot.exercises.first { $0.id == Fixtures.bench.id }?.isArchived == true)
}

@Test("History is newest first and respects the limit")
func history() async throws {
    let sessions = try await InMemoryStore(Fixtures.sampleContents).workouts.history(exerciseID: Fixtures.bench.id, limit: 3)
    #expect(sessions.count == 3)
    #expect(sessions.map(\.startedAt) == sessions.map(\.startedAt).sorted(by: >))
}
