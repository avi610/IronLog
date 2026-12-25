import DesignSystem
import Domain
import Foundation
import Observation
import Session

/// What the active workout screen shows besides the session itself: which field is being typed in,
/// what finishing would do, and the result. The session stays the only owner of the workout.
@MainActor
@Observable
final class WorkoutModel {
    struct Pad: Equatable {
        var field: SetField
        var entry: NumberEntry
    }

    enum FinishStep: Equatable {
        case finish
        /// Some sets are unchecked and would be dropped.
        case confirm(unchecked: Int)
        /// Only keeping going or discarding makes sense.
        case nothingChecked
        /// A checked set lost its reps or time.
        case fix(SetField)
    }

    enum Problem: Equatable {
        case finishFailed(String), discardFailed(String), incompleteSet
    }

    let session: ActiveWorkoutStore
    let exercises: any ExerciseRepository
    private let settingsStore: any SettingsStore

    /// `nil` until loaded.
    private(set) var settings: AppSettings?
    /// Includes archived exercises. `nil` until loaded.
    private(set) var catalog: [UUID: Exercise]?
    private(set) var summary: WorkoutSummaryResult?
    /// Records could not be worked out, so an empty list does not mean there were none.
    private(set) var isMissingRecords = false
    private(set) var isDiscarded = false
    private(set) var isEnding = false
    /// An exercise that was just added and should be scrolled to.
    private(set) var newExerciseID: UUID?
    private var openPad: Pad?
    private var reportedProblem: Problem?

    init(session: ActiveWorkoutStore, exercises: any ExerciseRepository, settings: any SettingsStore) {
        self.session = session
        self.exercises = exercises
        settingsStore = settings
    }

    /// Follows settings and the catalog until cancelled.
    func observe() async {
        async let settings: Void = observeSettings()
        async let catalog: Void = observeCatalog()
        _ = await (settings, catalog)
    }

    private func observeSettings() async {
        for await value in settingsStore.observe() {
            let old = settings
            settings = value
            // An open pad would keep typing in the old unit.
            if old != nil, old != value, let field = openPad?.field { focus(field) }
        }
    }

    private func observeCatalog() async {
        for await value in exercises.observeAll() {
            catalog = Dictionary(value.map { ($0.id, $0) }, uniquingKeysWith: { _, last in last })
        }
    }

    // MARK: Reading

    private var performed: [WorkoutExercise] { session.state?.workout.exercises ?? [] }

    func exercise(_ id: UUID) -> Exercise? { catalog?[id] }
    func name(of id: UUID) -> String { catalog?[id]?.name ?? "Unknown exercise" }

    private func find(_ setID: UUID) -> (exercise: Exercise?, set: SetEntry)? {
        for performed in performed {
            if let set = performed.sets.first(where: { $0.id == setID }) { return (exercise(performed.exerciseID), set) }
        }
        return nil
    }

    // MARK: Number pad

    /// The field being typed in. `nil` once its set is gone, whoever removed it.
    var pad: Pad? {
        guard let openPad, find(openPad.field.setID) != nil else { return nil }
        return openPad
    }

    func focus(_ field: SetField) {
        guard !session.isClosing, let settings, let (_, set) = find(field.setID) else { return }
        openPad = Pad(field: field, entry: SetText.entry(for: field.kind, in: set, settings: settings))
    }

    /// Stores every key press straight away, so no way of leaving the pad can lose a value.
    func type(_ entry: NumberEntry) {
        guard let field = pad?.field else { return }
        openPad?.entry = entry
        session.updateSet(id: field.setID) { set in
            switch field.kind {
            case .weight: set.weight = entry.weight
            case .reps: set.reps = entry.reps
            case .duration: set.duration = entry.duration
            }
        }
    }

    var nextField: SetField? {
        pad.flatMap { WorkoutLayout.field(after: $0.field, in: performed, catalog: catalog ?? [:]) }
    }

    func focusNext() {
        if let nextField { focus(nextField) } else { closePad() }
    }

    func closePad() { openPad = nil }

    // MARK: Sets

    /// Checks or unchecks a set. One that is missing a value opens the pad on it instead.
    func toggle(_ setID: UUID) {
        guard let (exercise, set) = find(setID) else { return }
        if !set.isCompleted, let missing = WorkoutLayout.missingField(in: set, exercise: exercise) {
            focus(SetField(setID: setID, kind: missing))
            return
        }
        do {
            try session.toggleSet(id: setID)
            if !set.isCompleted, openPad?.field.setID == setID { closePad() }
        } catch SessionError.missingValues {
            focus(SetField(setID: setID, kind: WorkoutLayout.requiredField(for: exercise)))
        } catch {
            // The set is gone or the workout is ending, and the screen already shows that.
        }
    }

    /// Without a last performance to fill it in, a new set repeats the one above it.
    func addSet(to exerciseID: UUID) {
        let before = performed.first { $0.id == exerciseID }?.sets ?? []
        session.addSet(to: exerciseID)
        guard let added = performed.first(where: { $0.id == exerciseID })?.sets.last,
            added.id != before.last?.id, added.weight == nil, added.reps == nil, added.duration == nil,
            let above = before.last(where: { $0.kind != .warmup })
        else { return }
        session.updateSet(id: added.id) { set in
            set.weight = above.weight
            set.reps = above.reps
            set.duration = above.duration
        }
    }

    // MARK: Exercises

    func addExercises(_ ids: [UUID]) async {
        let known = Set(performed.map(\.id))
        await session.addExercises(ids)
        newExerciseID = performed.first { !known.contains($0.id) }?.id
    }

    func replace(_ id: UUID, with exerciseID: UUID) async {
        // The set may keep its ID but change its values and columns.
        closePad()
        await session.replaceExercise(id: id, with: exerciseID)
    }

    func canMove(_ id: UUID, _ direction: WorkoutLayout.Direction) -> Bool {
        WorkoutLayout.move(id, direction, in: performed) != nil
    }

    func move(_ id: UUID, _ direction: WorkoutLayout.Direction) {
        guard let move = WorkoutLayout.move(id, direction, in: performed) else { return }
        session.moveExercises(fromOffsets: move.source, toOffset: move.destination)
    }

    /// Groups the exercises and brings them together below the first one.
    func makeSuperset(_ ids: Set<UUID>) {
        session.setSuperset(ids: ids)
        let members = performed.indices.filter { ids.contains(performed[$0].id) }
        guard members.count >= 2, let first = members.first else { return }
        session.moveExercises(fromOffsets: IndexSet(members.dropFirst()), toOffset: first + 1)
    }

    /// Moves the exercise below the ones that stay grouped, so it does not sit in the middle of them.
    func leaveSuperset(_ id: UUID) {
        guard let index = performed.firstIndex(where: { $0.id == id }), let group = performed[index].supersetGroup,
            let last = performed.lastIndex(where: { $0.supersetGroup == group })
        else { return }
        let isBetween = index != last && index > 0 && performed[index - 1].supersetGroup == group
        session.clearSuperset(id: id)
        if isBetween { session.moveExercises(fromOffsets: [index], toOffset: last + 1) }
    }

    func rename(_ name: String) {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if !name.isEmpty { session.rename(name) }
    }

    // MARK: Ending

    var finishStep: FinishStep {
        var unchecked = 0
        var checked = 0
        var broken: SetField?
        for performed in performed {
            let exercise = exercise(performed.exerciseID)
            for set in performed.sets {
                guard set.isCompleted else {
                    unchecked += 1
                    continue
                }
                checked += 1
                if broken == nil, !WorkoutLayout.hasRequiredValue(set, exercise: exercise) {
                    broken = SetField(setID: set.id, kind: WorkoutLayout.requiredField(for: exercise))
                }
            }
        }
        if checked == 0 { return .nothingChecked }
        if let broken { return .fix(broken) }
        return unchecked > 0 ? .confirm(unchecked: unchecked) : .finish
    }

    /// An incomplete set stops being a problem as soon as it is filled in, unchecked or deleted.
    var problem: Problem? {
        if reportedProblem == .incompleteSet {
            guard case .fix = finishStep else { return nil }
        }
        return reportedProblem
    }

    func showIncompleteSet(_ field: SetField) {
        reportedProblem = .incompleteSet
        focus(field)
    }

    func finish() async {
        guard !isEnding else { return }
        isEnding = true
        defer { isEnding = false }
        closePad()
        reportedProblem = nil
        do {
            let result = try await session.finish()
            if case .historyUnavailable = session.lastError { isMissingRecords = true }
            summary = result
        } catch SessionError.incompleteSets(let ids) {
            let kind = ids.first.flatMap(find).map { WorkoutLayout.requiredField(for: $0.exercise) }
            if let id = ids.first, let kind { showIncompleteSet(SetField(setID: id, kind: kind)) }
        } catch {
            reportedProblem = .finishFailed(error.localizedDescription)
        }
    }

    /// Returns whether the workout is gone.
    func discard() async -> Bool {
        guard !isEnding else { return false }
        isEnding = true
        defer { isEnding = false }
        closePad()
        reportedProblem = nil
        do {
            try await session.discard()
            isDiscarded = true
        } catch {
            reportedProblem = .discardFailed(error.localizedDescription)
        }
        return isDiscarded
    }

    func dismissProblem() { reportedProblem = nil }
}
