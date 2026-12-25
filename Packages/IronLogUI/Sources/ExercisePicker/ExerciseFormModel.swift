import Domain
import Foundation
import Observation

/// Creates an exercise or edits one. Only the notes of a built-in exercise can change.
@MainActor
@Observable
package final class ExerciseFormModel {
    package enum NameMatch: Equatable { case active(String), archived(String) }

    package var name: String
    package var primaryMuscle: Muscle? { didSet { secondaryMuscles.removeAll { $0 == primaryMuscle } } }
    package private(set) var secondaryMuscles: [Muscle]
    package var equipment: Equipment? { didSet { suggestLoadKind() } }
    package private(set) var loadKind: LoadKind
    package var metric: SetMetric
    package var notes: String

    package private(set) var isSaving = false
    package var errorMessage: String?

    package let original: Exercise?
    @ObservationIgnored private let id: UUID
    @ObservationIgnored private let repository: any ExerciseRepository
    @ObservationIgnored private let otherNames: [String: NameMatch]
    @ObservationIgnored private let initialValues: Values
    @ObservationIgnored private var hasChosenLoadKind: Bool

    private struct Values: Equatable {
        var name: String
        var primaryMuscle: Muscle?
        var secondaryMuscles: [Muscle]
        var equipment: Equipment?
        var loadKind: LoadKind
        var metric: SetMetric
        var notes: String
    }

    /// - Parameter catalog: every exercise including archived ones, to warn about duplicate names.
    package init(
        repository: any ExerciseRepository, catalog: [Exercise], editing original: Exercise? = nil,
        name: String = "", muscle: Muscle? = nil, equipment: Equipment? = nil
    ) {
        self.repository = repository
        self.original = original
        id = original?.id ?? UUID()
        let values = Values(
            name: original?.name ?? name, primaryMuscle: original?.primaryMuscle ?? muscle,
            secondaryMuscles: original?.secondaryMuscles ?? [], equipment: original?.equipment ?? equipment,
            loadKind: original?.loadKind ?? (equipment == .bodyweight ? .bodyweight : .external),
            metric: original?.metric ?? .reps, notes: original?.notes ?? "")
        initialValues = values
        self.name = values.name
        primaryMuscle = values.primaryMuscle
        secondaryMuscles = values.secondaryMuscles
        self.equipment = values.equipment
        loadKind = values.loadKind
        metric = values.metric
        notes = values.notes
        hasChosenLoadKind = original != nil

        var names: [String: NameMatch] = [:]
        for exercise in catalog where exercise.id != original?.id {
            let key = Self.key(exercise.name)
            if case .active = names[key] { continue }
            names[key] = exercise.isArchived ? .archived(exercise.name) : .active(exercise.name)
        }
        otherNames = names
    }

    package var editsNotesOnly: Bool { original?.isCustom == false }
    package var trimmedName: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }
    package var hasChanges: Bool { values != initialValues }

    /// Another exercise with the same name, ignoring case, accents and punctuation.
    package var duplicate: NameMatch? { trimmedName.isEmpty ? nil : otherNames[Self.key(trimmedName)] }

    /// What is still needed before saving, such as "Add a name and a main muscle."
    package var missing: String? {
        let parts = [
            trimmedName.isEmpty ? "a name" : nil, primaryMuscle == nil ? "a main muscle" : nil,
            equipment == nil ? "equipment" : nil,
        ].compactMap(\.self)
        return parts.isEmpty ? nil : "Add \(parts.formatted(.list(type: .and).locale(Locale(identifier: "en_GB"))))."
    }

    package var canSave: Bool { missing == nil && !isSaving }

    /// Past workouts keep their sets, but these two settings decide how they are counted.
    package var changesPastWorkouts: Bool {
        guard let original else { return false }
        return loadKind != original.loadKind || metric != original.metric
    }

    package func choose(_ loadKind: LoadKind) {
        self.loadKind = loadKind
        hasChosenLoadKind = true
    }

    package func toggleSecondary(_ muscle: Muscle) {
        if secondaryMuscles.contains(muscle) {
            secondaryMuscles.removeAll { $0 == muscle }
        } else if muscle != primaryMuscle {
            secondaryMuscles.append(muscle)
        }
    }

    /// The saved exercise, or `nil` with `errorMessage` set if it could not be saved.
    package func save() async -> Exercise? {
        guard canSave, let primaryMuscle, let equipment else { return nil }
        isSaving = true
        errorMessage = nil
        defer { isSaving = false }

        var exercise = original ?? Exercise(
            id: id, name: trimmedName, primaryMuscle: primaryMuscle, equipment: equipment, isCustom: true)
        exercise.notes = notes.trimmingCharacters(in: .whitespacesAndNewlines)
        if !editsNotesOnly {
            exercise.name = trimmedName
            exercise.primaryMuscle = primaryMuscle
            exercise.secondaryMuscles = secondaryMuscles
            exercise.equipment = equipment
            exercise.loadKind = loadKind
            exercise.metric = metric
        }
        do {
            try await repository.save(exercise)
            return exercise
        } catch {
            errorMessage = error.localizedDescription
            return nil
        }
    }

    private var values: Values {
        Values(
            name: name, primaryMuscle: primaryMuscle, secondaryMuscles: secondaryMuscles, equipment: equipment,
            loadKind: loadKind, metric: metric, notes: notes)
    }

    /// Most bodyweight exercises count weight as an addition, until the user says otherwise.
    private func suggestLoadKind() {
        if !hasChosenLoadKind { loadKind = equipment == .bodyweight ? .bodyweight : .external }
    }

    /// Names without letters or digits are compared as they are.
    private static func key(_ name: String) -> String {
        let joined = SearchText(name).joined
        return joined.isEmpty ? name.trimmingCharacters(in: .whitespacesAndNewlines) : joined
    }
}
