import Domain
import Foundation

/// One number the user can type in a set row.
struct SetField: Hashable, Sendable {
    enum Kind: Hashable, Sendable { case weight, reps, duration }

    var setID: UUID
    var kind: Kind
}

/// Exercises drawn in one card: a single exercise, or neighbours in the same superset.
struct ExerciseBlock: Identifiable, Hashable {
    /// "A" for the first superset in the workout, "B" for the second. `nil` outside a superset.
    var supersetName: String?
    var exercises: [WorkoutExercise]

    var id: UUID? { exercises.first?.id }
}

/// How the workout is laid out and stepped through. Pure, so it can be tested without views.
enum WorkoutLayout {
    // MARK: Cards

    static func blocks(_ exercises: [WorkoutExercise]) -> [ExerciseBlock] {
        var groups: [Int] = []
        var blocks: [ExerciseBlock] = []
        var previousGroup: Int?
        for performed in exercises {
            if let group = performed.supersetGroup, group == previousGroup {
                blocks[blocks.count - 1].exercises.append(performed)
            } else {
                if let group = performed.supersetGroup, !groups.contains(group) { groups.append(group) }
                let position = performed.supersetGroup.flatMap(groups.firstIndex)
                blocks.append(ExerciseBlock(supersetName: position.map(letter), exercises: [performed]))
            }
            previousGroup = performed.supersetGroup
        }
        return blocks
    }

    private static func letter(_ position: Int) -> String {
        position < 26 ? String(UnicodeScalar(UInt8(65 + position))) : "\(position + 1)"
    }

    enum Direction { case up, down }

    /// Arguments for `moveExercises`, or `nil` at the end of the list. An exercise moves within its
    /// superset first; from the edge the whole superset moves, so moving never splits one.
    static func move(
        _ exerciseID: UUID, _ direction: Direction, in exercises: [WorkoutExercise]
    ) -> (source: IndexSet, destination: Int)? {
        guard let index = exercises.firstIndex(where: { $0.id == exerciseID }) else { return nil }
        var ranges: [Range<Int>] = []
        for block in blocks(exercises) {
            let start = ranges.last?.upperBound ?? 0
            ranges.append(start..<start + block.exercises.count)
        }
        guard let position = ranges.firstIndex(where: { $0.contains(index) }) else { return nil }
        let own = ranges[position]
        switch direction {
        case .up:
            if index > own.lowerBound { return ([index], index - 1) }
            return position > 0 ? (IndexSet(own), ranges[position - 1].lowerBound) : nil
        case .down:
            if index + 1 < own.upperBound { return ([index], index + 2) }
            return position + 1 < ranges.count ? (IndexSet(own), ranges[position + 1].upperBound) : nil
        }
    }

    // MARK: Fields

    static func fields(for exercise: Exercise?) -> [SetField.Kind] {
        [.weight, requiredField(for: exercise)]
    }

    /// The value a set needs before it can be checked.
    static func requiredField(for exercise: Exercise?) -> SetField.Kind {
        exercise?.metric == .duration ? .duration : .reps
    }

    static func hasRequiredValue(_ set: SetEntry, exercise: Exercise?) -> Bool {
        switch requiredField(for: exercise) {
        case .duration: (set.duration ?? 0) > 0
        default: (set.reps ?? 0) > 0
        }
    }

    /// Where to start typing before the set can be checked, or `nil` when it is ready.
    /// An empty weight comes first, except for bodyweight exercises, where it means nothing added.
    static func missingField(in set: SetEntry, exercise: Exercise?) -> SetField.Kind? {
        guard !hasRequiredValue(set, exercise: exercise) else { return nil }
        if set.weight == nil, exercise?.loadKind != .bodyweight { return .weight }
        return requiredField(for: exercise)
    }

    /// The rest of the row, then the first field of the next unchecked set.
    static func field(
        after field: SetField, in exercises: [WorkoutExercise], catalog: [UUID: Exercise]
    ) -> SetField? {
        let order = setOrder(exercises)
        guard let position = order.firstIndex(where: { $0.set.id == field.setID }) else { return nil }
        let kinds = fields(for: catalog[order[position].exerciseID])
        if let index = kinds.firstIndex(of: field.kind), index + 1 < kinds.count {
            return SetField(setID: field.setID, kind: kinds[index + 1])
        }
        return order[(position + 1)...].first { !$0.set.isCompleted }.map {
            SetField(setID: $0.set.id, kind: fields(for: catalog[$0.exerciseID])[0])
        }
    }

    /// Every set in the order it is performed. Supersets alternate between their exercises,
    /// with warm-up rounds first, as the session does when deciding when to rest.
    static func setOrder(_ exercises: [WorkoutExercise]) -> [(exerciseID: UUID, set: SetEntry)] {
        var visited: Set<Int> = []
        return exercises.flatMap { performed -> [(exerciseID: UUID, set: SetEntry)] in
            guard let group = performed.supersetGroup else { return performed.sets.map { (performed.exerciseID, $0) } }
            guard visited.insert(group).inserted else { return [] }
            let members = exercises.filter { $0.supersetGroup == group }
            return [true, false].flatMap { isWarmup in
                let rounds = members.map { member in
                    (member.exerciseID, member.sets.filter { ($0.kind == .warmup) == isWarmup })
                }
                return (0..<(rounds.map(\.1.count).max() ?? 0)).flatMap { round in
                    rounds.compactMap { round < $0.1.count ? ($0.0, $0.1[round]) : nil }
                }
            }
        }
    }
}
