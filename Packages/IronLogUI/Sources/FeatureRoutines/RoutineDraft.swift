import Domain
import Foundation

/// A routine being edited. Rep limits are separate and optional here, because a half-typed
/// maximum ("1" on the way to "12") would make `RepRange` swap the two.
struct RoutineDraft: Equatable {
    struct Exercise: Equatable, Identifiable {
        let id: UUID
        var exerciseID: UUID
        var supersetGroup: Int?
        var restSeconds: Int
        var sets: [Set]
    }

    struct Set: Equatable, Identifiable {
        let id: UUID
        var kind = SetKind.working
        var weight: Weight?
        var minReps: Int?
        var maxReps: Int?
        var duration: TimeInterval?
        /// Not editable here, but kept.
        var rpe: Double?
        var isAMRAP = false
    }

    enum Problem: Equatable {
        case noName, noExercises

        var message: String {
            switch self {
            case .noName: "Give the routine a name."
            case .noExercises: "Add at least one exercise."
            }
        }
    }

    let id: UUID
    var name = ""
    var notes = ""
    private(set) var exercises: [Exercise] = []
    let sortIndex: Int

    /// An empty routine.
    init(id: UUID = UUID(), sortIndex: Int) {
        self.id = id
        self.sortIndex = sortIndex
    }

    init(_ routine: Routine) {
        id = routine.id
        name = routine.name
        notes = routine.notes
        sortIndex = routine.sortIndex
        exercises = routine.exercises.map { exercise in
            Exercise(
                id: exercise.id, exerciseID: exercise.exerciseID, supersetGroup: exercise.supersetGroup,
                restSeconds: exercise.restSeconds, sets: exercise.sets.map(Set.init))
        }
    }

    // MARK: Saving

    var problem: Problem? {
        if trimmedName.isEmpty { return .noName }
        return exercises.isEmpty ? .noExercises : nil
    }

    private var trimmedName: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }

    func routine(updatedAt: Date, metric: (UUID) -> SetMetric?) -> Routine {
        Routine(
            id: id, name: trimmedName, notes: notes.trimmingCharacters(in: .whitespacesAndNewlines),
            exercises: exercises.map { exercise in
                RoutineExercise(
                    id: exercise.id, exerciseID: exercise.exerciseID, supersetGroup: exercise.supersetGroup,
                    restSeconds: exercise.restSeconds,
                    sets: exercise.sets.map { $0.template(metric: metric(exercise.exerciseID)) })
            },
            sortIndex: sortIndex, updatedAt: updatedAt)
    }

    // MARK: Exercises and sets

    mutating func add(exerciseIDs: [UUID], restSeconds: Int) {
        exercises += exerciseIDs.map {
            Exercise(id: UUID(), exerciseID: $0, restSeconds: restSeconds, sets: [Set(id: UUID())])
        }
    }

    mutating func remove(exercise id: UUID) {
        exercises.removeAll { $0.id == id }
        removeLoneSupersets()
    }

    /// Repeats the last set, so usually only one set needs typing.
    mutating func addSet(to exerciseID: UUID) {
        guard let index = position(of: exerciseID) else { return }
        exercises[index].sets.append(exercises[index].sets.last?.copy() ?? Set(id: UUID()))
    }

    mutating func remove(set setID: UUID, from exerciseID: UUID) {
        guard let index = position(of: exerciseID) else { return }
        exercises[index].sets.removeAll { $0.id == setID }
    }

    mutating func setRest(_ seconds: Int, for exerciseID: UUID) {
        guard let index = position(of: exerciseID) else { return }
        exercises[index].restSeconds = max(0, seconds)
    }

    mutating func update(set setID: UUID, in exerciseID: UUID, _ change: (inout Set) -> Void) {
        guard let index = position(of: exerciseID),
              let setIndex = exercises[index].sets.firstIndex(where: { $0.id == setID })
        else { return }
        change(&exercises[index].sets[setIndex])
    }

    func position(of exerciseID: UUID) -> Int? { exercises.firstIndex { $0.id == exerciseID } }

    // MARK: Order and supersets

    /// Takes the same arguments as SwiftUI's `onMove`. An exercise dropped inside a superset joins it,
    /// and one moved away from its superset leaves it.
    mutating func move(fromOffsets source: IndexSet, toOffset destination: Int) {
        let moving = source.filter(exercises.indices.contains).map { exercises[$0] }
        let ids = moving.map(\.id)
        let target = min(max(destination, 0), exercises.count)
        let insertion = target - source.count { $0 < target }
        exercises.removeAll { ids.contains($0.id) }
        exercises.insert(contentsOf: moving, at: insertion)

        for id in ids {
            guard let index = position(of: id) else { continue }
            let above = index > 0 ? exercises[index - 1].supersetGroup : nil
            let below = index + 1 < exercises.count ? exercises[index + 1].supersetGroup : nil
            let own = exercises[index].supersetGroup
            if let above, above == below {
                exercises[index].supersetGroup = above
            } else if own != above && own != below {
                exercises[index].supersetGroup = nil
            }
        }
        removeLoneSupersets()
    }

    /// Joins the exercise and the one below it, with any supersets they are already in.
    mutating func supersetWithNext(_ id: UUID) {
        guard let index = position(of: id), index + 1 < exercises.count else { return }
        let old = [exercises[index].supersetGroup, exercises[index + 1].supersetGroup].compactMap(\.self)
        let group = old.first ?? (exercises.compactMap(\.supersetGroup).max() ?? 0) + 1
        for position in exercises.indices {
            if position == index || position == index + 1 || exercises[position].supersetGroup.map(old.contains) == true {
                exercises[position].supersetGroup = group
            }
        }
    }

    /// Takes one exercise out. From the middle of a superset it moves below it, so the rest stay together.
    mutating func leaveSuperset(_ id: UUID) {
        guard let index = position(of: id), let group = exercises[index].supersetGroup else { return }
        exercises[index].supersetGroup = nil
        let isInside = exercises[..<index].contains { $0.supersetGroup == group }
        if isInside, let last = exercises.lastIndex(where: { $0.supersetGroup == group }), last > index {
            exercises.insert(exercises.remove(at: index), at: last)
        }
        removeLoneSupersets()
    }

    /// "Superset A", lettered from the top.
    func supersetName(of exercise: Exercise) -> String? {
        guard let group = exercise.supersetGroup else { return nil }
        var groups: [Int] = []
        for case let other? in exercises.map(\.supersetGroup) where !groups.contains(other) { groups.append(other) }
        guard let index = groups.firstIndex(of: group) else { return nil }
        return index < 26 ? "Superset \(Character(UnicodeScalar(UInt8(65 + index))))" : "Superset \(index + 1)"
    }

    private mutating func removeLoneSupersets() {
        let sizes = Dictionary(grouping: exercises.compactMap(\.supersetGroup)) { $0 }.mapValues(\.count)
        for index in exercises.indices {
            if let group = exercises[index].supersetGroup, sizes[group] == 1 { exercises[index].supersetGroup = nil }
        }
    }
}

extension RoutineDraft.Set {
    init(_ template: SetTemplate) {
        let reps = template.target.reps
        self.init(
            id: template.id, kind: template.kind, weight: template.target.weight, minReps: reps?.min,
            maxReps: reps.flatMap { $0.min == $0.max ? nil : $0.max }, duration: template.target.duration,
            rpe: template.target.rpe, isAMRAP: template.target.isAMRAP)
    }

    func copy() -> Self {
        Self(
            id: UUID(), kind: kind, weight: weight, minReps: minReps, maxReps: maxReps, duration: duration,
            rpe: rpe, isAMRAP: isAMRAP)
    }

    /// Keeps only what the exercise is measured in. Zero reps or seconds means no target.
    func template(metric: SetMetric?) -> SetTemplate {
        let limits = [minReps, maxReps].compactMap(\.self).filter { $0 > 0 }
        let reps = metric == .duration ? nil : limits.first.map { RepRange($0, limits.last ?? $0) }
        let seconds = metric == .reps ? nil : duration.flatMap { $0 > 0 ? $0 : nil }
        return SetTemplate(
            id: id, kind: kind,
            target: SetTarget(reps: reps, weight: weight, duration: seconds, rpe: rpe, isAMRAP: isAMRAP && reps != nil))
    }
}

extension [RoutineDraft.Set] {
    /// "1", "2" and so on, or a letter for other kinds. Warm-ups are not counted.
    func label(at index: Int) -> String {
        switch self[index].kind {
        case .warmup: "W"
        case .drop: "D"
        case .failure: "F"
        case .working: "\(self[...index].count { $0.kind != .warmup })"
        }
    }
}

extension SetKind {
    var name: String {
        switch self {
        case .warmup: "Warm-up"
        case .working: "Working"
        case .drop: "Drop set"
        case .failure: "To failure"
        }
    }
}
