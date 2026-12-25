import Domain
import Foundation
import TestSupport
@testable import ExercisePicker

/// The exercises that ship with the app, read from the source tree because `Persistence` keeps them private.
enum Catalog {
    static let exercises: [Exercise] = {
        struct Entry: Decodable {
            var id: UUID
            var name: String
            var primaryMuscle: Muscle
            var secondaryMuscles: [Muscle]
            var equipment: Equipment
            var loadKind: LoadKind
            var metric: SetMetric
        }
        let packages = URL(filePath: #filePath).deletingLastPathComponent()
            .appending(path: "../../..").standardizedFileURL
        let file = packages.appending(path: "IronLogCore/Sources/Persistence/Seed/exercises.json")
        let entries = try! JSONDecoder().decode([Entry].self, from: Data(contentsOf: file))
        return entries.map {
            Exercise(
                id: $0.id, name: $0.name, primaryMuscle: $0.primaryMuscle, secondaryMuscles: $0.secondaryMuscles,
                equipment: $0.equipment, loadKind: $0.loadKind, metric: $0.metric)
        }
    }()
}

@MainActor
func makeBrowser(
    _ exercises: [Exercise] = Catalog.exercises, grouping: ExerciseBrowser.Grouping = .alphabetical
) -> ExerciseBrowser {
    let browser = ExerciseBrowser(repository: InMemoryStore().exercises, grouping: grouping)
    browser.receive(exercises)
    return browser
}

extension ExerciseBrowser {
    var visible: [Exercise] {
        guard case .sections(let sections) = content else { return [] }
        return sections.flatMap(\.exercises)
    }

    func names(for query: String) -> [String] {
        self.query = query
        return visible.map(\.name)
    }
}

struct SaveFailure: LocalizedError {
    var errorDescription: String? { "The disk is full." }
}

struct FailingRepository: ExerciseRepository {
    func observeAll() -> AsyncStream<[Exercise]> { AsyncStream { $0.finish() } }
    func save(_ exercise: Exercise) async throws { throw SaveFailure() }
    func removeOrArchive(id: UUID) async throws { throw SaveFailure() }
}
