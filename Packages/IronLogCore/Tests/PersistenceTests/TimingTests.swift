import Domain
import Foundation
import Testing
import TestSupport

@testable import Persistence

@Suite("Timing", .serialized)
struct TimingTests {
    /// Limits are far above normal, so this fails only if something becomes drastically slower.
    @Test("1,000 workouts with 25,000 sets stay fast")
    func largeHistory() async throws {
        try await withStoreFile { url in
            let clock = ContinuousClock()
            func measure<T>(_ name: String, limit: Duration, _ body: () async throws -> T) async throws -> T {
                let start = clock.now
                let result = try await body()
                let time = clock.now - start
                print("TIMING \(name): \(time.formatted(.units(allowed: [.milliseconds], fractionalPart: .show(length: 1))))")
                #expect(time < limit, "\(name)")
                return result
            }

            let ids = Array(try ExerciseCatalog.load().map(\.id).prefix(20))
            var snapshot = Everything.snapshot
            snapshot.exercises = try ExerciseCatalog.load()
            snapshot.workouts = (0..<1_000).map { index in
                Fixtures.workout(daysAgo: Double(index), exercises: (0..<5).map { slot in
                    WorkoutExercise(exerciseID: ids[(index + slot) % 20], sets: (0..<5).map { _ in
                        Fixtures.completedSet(60 + Double(index % 40), x: 5)
                    })
                })
            }
            let full = snapshot
            do {
                let store = try await LocalStore.open(at: url)
                try await measure("replace all", limit: .seconds(60)) { try await store.backup.replaceAll(with: full) }
            }

            let store = try await measure("open", limit: .seconds(5)) { try await LocalStore.open(at: url) }
            let summaries = try #require(await current(store.workouts.observeCompleted()))
            #expect(summaries.count == 1_000)
            #expect(summaries.reduce(0) { $0 + $1.completedSetCount } == 25_000)

            let all = try await measure("exercise history, all 250", limit: .seconds(3)) {
                try await store.workouts.history(exerciseID: ids[0], limit: nil)
            }
            #expect(all.count == 250)
            let latest = try await measure("exercise history, latest 1", limit: .seconds(1)) {
                try await store.workouts.history(exerciseID: ids[0], limit: 1)
            }
            #expect(latest.count == 1)
            let loaded = try await measure("load one workout", limit: .seconds(1)) {
                try await store.workouts.workout(id: full.workouts[500].id)
            }
            #expect(loaded == full.workouts[500])
            let extra = Fixtures.workout(daysAgo: 0, exercises: full.workouts[0].exercises)
            try await measure("save active workout", limit: .seconds(1)) {
                try await store.workouts.saveActive(ActiveWorkoutState(workout: extra))
            }
            try await measure("finish", limit: .seconds(3)) {
                try await store.workouts.finish(extra, updatedRun: nil)
            }
            try await measure("change load kind", limit: .seconds(10)) {
                var exercise = full.exercises[0]
                exercise.loadKind = .assisted
                try await store.exercises.save(exercise)
            }
            let exported = try await measure("export", limit: .seconds(20)) {
                try await store.backup.exportSnapshot()
            }
            #expect(exported.workouts.count == 1_001)
        }
    }
}
