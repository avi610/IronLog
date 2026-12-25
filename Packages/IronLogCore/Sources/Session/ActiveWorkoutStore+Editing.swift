import Domain
import Foundation

// `id` is always the ID of a set or exercise inside the active workout. Edits to something that is
// no longer there are ignored, because a text field can report a change after its row is deleted.

extension ActiveWorkoutStore {
    // MARK: Sets

    /// Changes a set's values or kind. Saved after a short pause. Use `toggleSet` to check it:
    /// changes to `id` and `completedAt` are ignored.
    public func updateSet(id: UUID, _ change: (inout SetEntry) -> Void) {
        edit(save: .afterPause) { state in
            guard let (exercise, set) = state.position(ofSet: id) else { return }
            let original = state.workout.exercises[exercise].sets[set]
            var edited = original
            change(&edited)
            state.workout.exercises[exercise].sets[set] = SetEntry(
                id: original.id, kind: edited.kind, target: edited.target, weight: edited.weight,
                reps: edited.reps, duration: edited.duration, rpe: edited.rpe, completedAt: original.completedAt)
        }
    }

    /// Checks a set and starts rest, or unchecks it and cancels the rest it started.
    /// Throws `missingValues` if the set has no reps or duration yet.
    public func toggleSet(id: UUID) throws {
        guard !isClosing else { throw SessionError.closing }
        guard let state else { throw SessionError.noActiveWorkout }
        guard let (exerciseIndex, setIndex) = state.position(ofSet: id) else { throw SessionError.setNotFound(id) }
        let performed = state.workout.exercises[exerciseIndex]
        let set = performed.sets[setIndex]

        if set.isCompleted {
            edit { state in
                state.workout.exercises[exerciseIndex].sets[setIndex].completedAt = nil
                if state.rest?.setID == id { state.rest = nil }
            }
            return
        }

        guard WorkoutRules.hasRequiredValues(set, exercise: catalog[performed.exerciseID]) else {
            throw SessionError.missingValues(setID: id)
        }
        let now = dependencies.now()
        edit { state in
            state.workout.exercises[exerciseIndex].sets[setIndex].completedAt = now
            if performed.restSeconds > 0,
                WorkoutRules.startsRest(setAt: setIndex, exerciseAt: exerciseIndex, in: state.workout.exercises) {
                state.rest = RestTimer(
                    setID: id, startedAt: now, endsAt: now.addingTimeInterval(TimeInterval(performed.restSeconds)))
            } else if let rest = state.rest, rest.endsAt <= now {
                state.rest = nil
            }
        }
    }

    /// Adds a set without a target, filled in from the last performance if it had that many sets.
    public func addSet(to exerciseID: UUID, kind: SetKind = .working) {
        edit { state in
            guard let index = state.position(ofExercise: exerciseID) else { return }
            let added = SetEntry(kind: kind)
            // Prefill a copy, so values the user cleared in other rows stay cleared.
            var filled = state.workout.exercises[index]
            filled.sets.append(added)
            prefill(&filled)
            state.workout.exercises[index].sets.append(filled.sets.last ?? added)
        }
    }

    /// Also cancels the rest that the set started.
    public func removeSet(id: UUID) {
        edit { state in
            guard let (exercise, set) = state.position(ofSet: id) else { return }
            state.workout.exercises[exercise].sets.remove(at: set)
            state.cancelRestIfSetIsGone()
        }
    }

    // MARK: Exercises

    /// Appends exercises from the catalog, each with the same sets as last time, or one empty set.
    public func addExercises(_ exerciseIDs: [UUID]) async {
        guard let workoutID = state?.workout.id, !exerciseIDs.isEmpty else { return }
        _ = try? await exclusively {
            guard self.state?.workout.id == workoutID else { return }
            await self.loadContext(for: exerciseIDs)
            let settings = await self.dependencies.settings.observe().current()
            let added = exerciseIDs.map { exerciseID in
                let kinds = self.lastPerformances[exerciseID]?.map(\.kind) ?? []
                var performed = WorkoutExercise(
                    exerciseID: exerciseID, restSeconds: settings?.defaultRestSeconds ?? 120,
                    sets: (kinds.isEmpty ? [.working] : kinds).map { SetEntry(kind: $0) })
                self.prefill(&performed)
                return performed
            }
            self.edit { $0.workout.exercises += added }
        }
    }

    /// Also cancels the rest that one of its sets started.
    public func removeExercise(id: UUID) {
        edit { state in
            state.workout.exercises.removeAll { $0.id == id }
            WorkoutRules.removeLoneSupersets(&state.workout.exercises)
            state.cancelRestIfSetIsGone()
        }
    }

    /// Swaps in another exercise for the sets still to do. Checked sets stay with the exercise they
    /// were done on, which is then kept above the new one. The new exercise leaves the program slot.
    public func replaceExercise(id: UUID, with exerciseID: UUID) async {
        guard let workoutID = state?.workout.id else { return }
        _ = try? await exclusively {
            guard self.state?.workout.id == workoutID else { return }
            await self.loadContext(for: [exerciseID])
            self.edit { state in
                guard let index = state.position(ofExercise: id) else { return }
                let old = state.workout.exercises[index]
                guard old.exerciseID != exerciseID else { return }
                let done = old.sets.filter(\.isCompleted)

                var remaining = old.sets.filter { !$0.isCompleted }.map { set in
                    SetEntry(
                        id: set.id, kind: set.kind,
                        target: WorkoutRules.target(set.target, movedTo: self.catalog[exerciseID]))
                }
                if remaining.isEmpty { remaining = [SetEntry()] }
                var replacement = WorkoutExercise(
                    id: done.isEmpty ? old.id : UUID(), exerciseID: exerciseID,
                    supersetGroup: old.supersetGroup, restSeconds: old.restSeconds, sets: remaining)
                self.prefill(&replacement)

                if done.isEmpty {
                    state.workout.exercises[index] = replacement
                } else {
                    state.workout.exercises[index].sets = done
                    state.workout.exercises.insert(replacement, at: index + 1)
                }
            }
        }
    }

    /// Takes the same arguments as SwiftUI's `onMove`.
    public func moveExercises(fromOffsets source: IndexSet, toOffset destination: Int) {
        edit { state in
            let exercises = state.workout.exercises
            let moving = source.filter(exercises.indices.contains)
            let target = min(max(destination, 0), exercises.count)
            var result = exercises.indices.filter { !moving.contains($0) }.map { exercises[$0] }
            result.insert(contentsOf: moving.map { exercises[$0] }, at: target - moving.count { $0 < target })
            state.workout.exercises = result
        }
    }

    /// Groups two or more exercises, taking them out of any group they were in.
    public func setSuperset(ids: Set<UUID>) {
        edit { state in
            let members = state.workout.exercises.indices.filter { ids.contains(state.workout.exercises[$0].id) }
            guard members.count >= 2 else { return }
            let group = (state.workout.exercises.compactMap(\.supersetGroup).max() ?? 0) + 1
            for index in members { state.workout.exercises[index].supersetGroup = group }
            WorkoutRules.removeLoneSupersets(&state.workout.exercises)
        }
    }

    /// Takes one exercise out of its superset. The group ends when only one other is left.
    public func clearSuperset(id: UUID) {
        edit { state in
            guard let index = state.position(ofExercise: id) else { return }
            state.workout.exercises[index].supersetGroup = nil
            WorkoutRules.removeLoneSupersets(&state.workout.exercises)
        }
    }

    /// Sets the rest after this exercise's sets. A timer that is already running keeps its end.
    public func setRest(seconds: Int, for exerciseID: UUID) {
        edit { state in
            guard let index = state.position(ofExercise: exerciseID) else { return }
            state.workout.exercises[index].restSeconds = max(0, seconds)
        }
    }

    // MARK: Text

    /// Saved after a short pause.
    public func rename(_ name: String) {
        edit(save: .afterPause) { $0.workout.name = name }
    }

    /// Notes for the whole workout. Saved after a short pause.
    public func setNotes(_ notes: String) {
        edit(save: .afterPause) { $0.workout.notes = notes }
    }

    /// Notes for one exercise. Saved after a short pause.
    public func setNotes(_ notes: String, for exerciseID: UUID) {
        edit(save: .afterPause) { state in
            guard let index = state.position(ofExercise: exerciseID) else { return }
            state.workout.exercises[index].notes = notes
        }
    }

    // MARK: Rest

    /// Moves the end of the rest. Ends it if nothing is left; restarts from now if it had run out.
    public func adjustRest(by seconds: TimeInterval) {
        let now = dependencies.now()
        edit { state in
            guard let rest = state.rest else { return }
            let end = max(rest.endsAt, now).addingTimeInterval(seconds)
            state.rest = end > now ? RestTimer(setID: rest.setID, startedAt: rest.startedAt, endsAt: end) : nil
        }
    }

    public func skipRest() {
        edit { $0.rest = nil }
    }
}

extension ActiveWorkoutState {
    fileprivate func position(ofExercise id: UUID) -> Int? {
        workout.exercises.firstIndex { $0.id == id }
    }

    fileprivate func position(ofSet id: UUID) -> (exercise: Int, set: Int)? {
        for (exerciseIndex, performed) in workout.exercises.enumerated() {
            if let setIndex = performed.sets.firstIndex(where: { $0.id == id }) { return (exerciseIndex, setIndex) }
        }
        return nil
    }

    fileprivate mutating func cancelRestIfSetIsGone() {
        if let rest, position(ofSet: rest.setID) == nil { self.rest = nil }
    }
}
