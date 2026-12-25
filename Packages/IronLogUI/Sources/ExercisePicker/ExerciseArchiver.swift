import Domain
import Foundation
import Observation

/// Removes and restores one exercise at a time, and reports failures.
@MainActor
@Observable
package final class ExerciseArchiver {
    package struct Failure: Equatable {
        package let title: String
        package let message: String
    }

    package var failure: Failure?
    package private(set) var isWorking = false
    @ObservationIgnored private let repository: any ExerciseRepository

    package init(repository: any ExerciseRepository) { self.repository = repository }

    package func remove(_ exercise: Exercise) async {
        await run(exercise.isCustom ? "Couldn't remove the exercise" : "Couldn't archive the exercise") {
            try await repository.removeOrArchive(id: exercise.id)
        }
    }

    package func restore(_ exercise: Exercise) async {
        var restored = exercise
        restored.isArchived = false
        await run("Couldn't restore the exercise") { [restored] in try await repository.save(restored) }
    }

    private func run(_ title: String, _ change: () async throws -> Void) async {
        guard !isWorking else { return }
        isWorking = true
        failure = nil
        defer { isWorking = false }
        do { try await change() } catch { failure = Failure(title: title, message: error.localizedDescription) }
    }
}
