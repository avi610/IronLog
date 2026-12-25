import Domain
import Foundation
import Synchronization
import TestSupport
@testable import FeatureRoutines

struct StorageFull: LocalizedError {
    var errorDescription: String? { "Storage is full." }
}

/// Fails every write while `isFailing` is set.
final class FlakyRoutines: RoutineRepository {
    private let base: any RoutineRepository
    private let failing = Mutex(true)

    init(_ base: any RoutineRepository) { self.base = base }

    var isFailing: Bool {
        get { failing.withLock { $0 } }
        set { failing.withLock { $0 = newValue } }
    }

    private func check() throws { if isFailing { throw StorageFull() } }

    func observeAll() -> AsyncStream<[Routine]> { base.observeAll() }
    func save(_ routine: Routine) async throws { try check(); try await base.save(routine) }
    func delete(id: UUID) async throws { try check(); try await base.delete(id: id) }
    func reorder(ids: [UUID]) async throws { try check(); try await base.reorder(ids: ids) }
}

func routine(_ name: String = "Full body", groups: [Int?] = [nil], sortIndex: Int = 0) -> Routine {
    Routine(
        name: name, notes: "Slow",
        exercises: groups.map { group in
            RoutineExercise(
                exerciseID: Fixtures.bench.id, supersetGroup: group, restSeconds: 90,
                sets: [
                    SetTemplate(kind: .warmup, target: SetTarget(reps: RepRange(10), weight: Weight(40, .kg))),
                    SetTemplate(target: SetTarget(reps: RepRange(5, 8), weight: Weight(80, .kg), rpe: 8)),
                ])
        },
        sortIndex: sortIndex, updatedAt: Fixtures.now)
}

/// Lets the model's streams deliver until `condition` holds. Fails by returning false, never by hanging.
@MainActor
func eventually(_ condition: () -> Bool) async -> Bool {
    for _ in 0..<100_000 {
        if condition() { return true }
        await Task.yield()
    }
    return condition()
}
