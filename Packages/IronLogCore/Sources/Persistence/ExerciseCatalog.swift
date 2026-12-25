import Domain
import Foundation

/// The exercises shipped with the app, from `Seed/exercises.json`.
enum ExerciseCatalog {
    private struct Entry: Decodable {
        var id: UUID
        var name: String
        var primaryMuscle: Muscle
        var secondaryMuscles: [Muscle]
        var equipment: Equipment
        var loadKind: LoadKind
        var metric: SetMetric
    }

    static func load() throws -> [Exercise] {
        guard let url = Bundle.module.url(forResource: "exercises", withExtension: "json") else {
            throw LocalStoreError.catalogMissing
        }
        return try JSONDecoder().decode([Entry].self, from: Data(contentsOf: url)).map { entry in
            Exercise(
                id: entry.id, name: entry.name, primaryMuscle: entry.primaryMuscle,
                secondaryMuscles: entry.secondaryMuscles, equipment: entry.equipment, loadKind: entry.loadKind,
                metric: entry.metric)
        }
    }
}
