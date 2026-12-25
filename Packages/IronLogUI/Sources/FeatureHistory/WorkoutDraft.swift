import Domain
import Foundation

/// Changes to a finished workout that have not been saved. Nothing is stored until `result()` is.
struct WorkoutDraft: Equatable {
    enum Problem: Equatable {
        case noName
        case endsBeforeStart
        case startsInFuture
        case endsInFuture
        case nothingCompleted
        /// Checked sets without reps, or without a time for timed exercises.
        case missingValues(setIDs: Set<UUID>)

        var message: String {
            switch self {
            case .noName: "Enter a name for the workout."
            case .endsBeforeStart: "The end can't be before the start."
            case .startsInFuture: "The start can't be in the future."
            case .endsInFuture: "The end can't be in the future."
            case .nothingCompleted: "Keep at least one completed set. To remove the whole workout, delete it instead."
            case .missingValues(let ids):
                ids.count == 1 ? "1 set needs reps or a time." : "\(ids.count) sets need reps or a time."
            }
        }
    }

    let original: Workout
    private(set) var workout: Workout
    private var addedSetIDs: Set<UUID> = []

    init(_ workout: Workout) {
        original = workout
        self.workout = workout
    }

    var hasChanges: Bool { workout != original }

    var name: String {
        get { workout.name }
        set { workout.name = newValue }
    }

    var notes: String {
        get { workout.notes }
        set { workout.notes = newValue }
    }

    var end: Date {
        get { workout.endedAt ?? workout.startedAt }
        set { workout.endedAt = newValue }
    }

    /// Picking another day moves the end by as many days. Changing only the time leaves the end alone.
    mutating func moveStart(to start: Date, calendar: Calendar) {
        let days = calendar.dateComponents(
            [.day], from: calendar.startOfDay(for: workout.startedAt), to: calendar.startOfDay(for: start)).day ?? 0
        if days != 0, let moved = calendar.date(byAdding: .day, value: days, to: end) { end = moved }
        workout.startedAt = start
    }

    // MARK: Sets and exercises

    func set(id: UUID) -> SetEntry? {
        position(ofSet: id).map { workout.exercises[$0.exercise].sets[$0.set] }
    }

    mutating func updateSet(id: UUID, _ change: (inout SetEntry) -> Void) {
        guard let (exercise, set) = position(ofSet: id) else { return }
        change(&workout.exercises[exercise].sets[set])
    }

    /// Adds a checked working set with the values of the set above it.
    mutating func addSet(to exerciseID: UUID) {
        guard let index = workout.exercises.firstIndex(where: { $0.id == exerciseID }) else { return }
        let sets = workout.exercises[index].sets
        let last = sets.last
        append(
            SetEntry(
                weight: last?.weight, reps: last?.reps, duration: last?.duration,
                completedAt: sets.compactMap(\.completedAt).max() ?? end),
            toExerciseAt: index)
    }

    /// For a set that was saved without being checked, which only imported files contain.
    mutating func markDone(setID: UUID) {
        let time = end
        updateSet(id: setID) { $0.completedAt = $0.completedAt ?? time }
        addedSetIDs.insert(setID)
    }

    mutating func removeSet(id: UUID) {
        guard let (exercise, set) = position(ofSet: id) else { return }
        workout.exercises[exercise].sets.remove(at: set)
    }

    /// Each new exercise starts with one empty set to fill in.
    mutating func addExercises(_ exerciseIDs: [UUID], restSeconds: Int) {
        for exerciseID in exerciseIDs {
            workout.exercises.append(WorkoutExercise(exerciseID: exerciseID, restSeconds: restSeconds))
            append(SetEntry(completedAt: end), toExerciseAt: workout.exercises.count - 1)
        }
    }

    mutating func removeExercise(id: UUID) {
        workout.exercises.removeAll { $0.id == id }
        Self.removeLoneSupersets(&workout)
    }

    mutating func setNotes(_ notes: String, forExercise id: UUID) {
        guard let index = workout.exercises.firstIndex(where: { $0.id == id }) else { return }
        workout.exercises[index].notes = notes
    }

    private mutating func append(_ set: SetEntry, toExerciseAt index: Int) {
        workout.exercises[index].sets.append(set)
        addedSetIDs.insert(set.id)
    }

    private func position(ofSet id: UUID) -> (exercise: Int, set: Int)? {
        for (exerciseIndex, performed) in workout.exercises.enumerated() {
            if let setIndex = performed.sets.firstIndex(where: { $0.id == id }) { return (exerciseIndex, setIndex) }
        }
        return nil
    }

    private static func removeLoneSupersets(_ workout: inout Workout) {
        let lone = WorkoutHistory.loneGroups(workout.exercises.map(\.supersetGroup))
        for index in workout.exercises.indices where workout.exercises[index].supersetGroup.map(lone.contains) == true {
            workout.exercises[index].supersetGroup = nil
        }
    }

    // MARK: Saving

    /// Everything that stops the draft from being saved. Empty means it is safe to save.
    func problems(catalog: [UUID: Exercise], now: Date) -> [Problem] {
        var result: [Problem] = []
        if trimmedName.isEmpty { result.append(.noName) }
        if end < workout.startedAt { result.append(.endsBeforeStart) }
        if workout.startedAt > now {
            result.append(.startsInFuture)
        } else if end > now {
            result.append(.endsInFuture)
        }
        let completed = workout.exercises.flatMap { performed in
            performed.sets.filter(\.isCompleted).map { ($0, catalog[performed.exerciseID]?.metric) }
        }
        if completed.isEmpty { result.append(.nothingCompleted) }
        let missing = completed.filter { !Self.hasRequiredValues($0.0, metric: $0.1) }.map(\.0.id)
        if !missing.isEmpty { result.append(.missingValues(setIDs: Set(missing))) }
        return result
    }

    private static func hasRequiredValues(_ set: SetEntry, metric: SetMetric?) -> Bool {
        let hasReps = (set.reps ?? 0) > 0
        let hasDuration = (set.duration ?? 0) > 0
        return switch metric {
        case .reps: hasReps
        case .duration: hasDuration
        case nil: hasReps || hasDuration
        }
    }

    /// The workout to store. Exercises left without sets are dropped, and set times stay inside the workout.
    func result() -> Workout {
        var result = workout
        result.name = trimmedName
        result.endedAt = end
        result.exercises.removeAll(where: \.sets.isEmpty)
        Self.removeLoneSupersets(&result)
        keepSetTimesInside(&result)
        return result
    }

    private var trimmedName: String { workout.name.trimmingCharacters(in: .whitespacesAndNewlines) }

    private func keepSetTimesInside(_ result: inout Workout) {
        let start = result.startedAt
        let end = max(start, end)
        let datesChanged = start != original.startedAt || result.endedAt != original.endedAt
        let isOutside = result.exercises.contains { performed in
            performed.sets.contains { $0.completedAt.map { $0 < start || $0 > end } ?? false }
        }
        guard isOutside else { return }
        // The sets no longer fit, so the whole workout moved: move them with it.
        let shift = start.timeIntervalSince(original.startedAt)
        for exercise in result.exercises.indices {
            for set in result.exercises[exercise].sets.indices {
                let entry = result.exercises[exercise].sets[set]
                // Times the user did not touch stay as they were saved, even odd ones.
                guard let time = entry.completedAt, datesChanged || addedSetIDs.contains(entry.id) else { continue }
                result.exercises[exercise].sets[set].completedAt = min(end, max(start, time.addingTimeInterval(shift)))
            }
        }
    }
}
