import Domain
import Foundation
import Observation
import Programs

@MainActor
@Observable
final class TrainModel {
    struct Failure: Equatable {
        enum Action: Equatable { case saveCopy(Routine), delete(Routine) }

        let action: Action
        let message: String

        var title: String {
            switch action {
            case .saveCopy: "Couldn't duplicate the routine"
            case .delete(let routine): "Couldn't delete “\(routine.name)”"
            }
        }
    }

    struct NextSession {
        let planned: PlannedSession
        let run: ProgramRun
    }

    /// `nil` until loaded, as are the other three.
    private(set) var routines: [Routine]?
    private(set) var catalog: [UUID: Exercise]?
    private(set) var settings: AppSettings?
    private var runs: [ProgramRun]?
    /// Stored rather than computed, because every plan gets new exercise IDs.
    private(set) var nextSession: NextSession?
    private(set) var failure: Failure?

    @ObservationIgnored private let routineRepository: any RoutineRepository
    @ObservationIgnored private let exerciseRepository: any ExerciseRepository
    @ObservationIgnored private let programRepository: any ProgramRepository
    @ObservationIgnored private let settingsStore: any SettingsStore
    @ObservationIgnored private let now: () -> Date
    @ObservationIgnored private let calendar: Calendar

    init(
        routines: any RoutineRepository, exercises: any ExerciseRepository, programs: any ProgramRepository,
        settings: any SettingsStore, now: @escaping () -> Date, calendar: Calendar = .current
    ) {
        routineRepository = routines
        exerciseRepository = exercises
        programRepository = programs
        settingsStore = settings
        self.now = now
        self.calendar = calendar
    }

    // MARK: Loading

    var isLoaded: Bool { routines != nil && catalog != nil && settings != nil && runs != nil }

    /// Follows storage until the task is cancelled.
    func observe() async {
        async let routines: Void = followRoutines()
        async let exercises: Void = followExercises()
        async let runs: Void = followRuns()
        async let settings: Void = followSettings()
        _ = await (routines, exercises, runs, settings)
    }

    private func followRoutines() async {
        for await value in routineRepository.observeAll() { routines = value }
    }

    private func followExercises() async {
        for await value in exerciseRepository.observeAll() { catalog = value.byID }
    }

    private func followRuns() async {
        for await value in programRepository.observeRuns() {
            runs = value
            planNextSession()
        }
    }

    private func followSettings() async {
        for await value in settingsStore.observe() {
            settings = value
            planNextSession()
        }
    }

    private func planNextSession() {
        guard let settings, let run = runs?.first(where: { $0.status == .active }) else {
            nextSession = nil
            return
        }
        let planned = ProgressionEngine.plan(run, settings: settings)
        nextSession = planned.exercises.isEmpty ? nil : NextSession(planned: planned, run: run)
    }

    // MARK: Showing

    func name(of exerciseID: UUID) -> String { catalog.name(of: exerciseID) }

    func exerciseNames(in routine: Routine) -> String {
        routine.exercises.map { name(of: $0.exerciseID) }.joined(separator: ", ")
    }

    var sessionCard: SessionCardContent? {
        guard let nextSession, let settings else { return nil }
        return SessionCardContent(
            session: nextSession.planned, run: nextSession.run, names: name(of:), unit: settings.unit)
    }

    /// "Evening workout"
    var emptyWorkoutName: String {
        switch calendar.component(.hour, from: now()) {
        case 5..<12: "Morning workout"
        case 12..<17: "Afternoon workout"
        case 17..<22: "Evening workout"
        default: "Night workout"
        }
    }

    // MARK: Changing routines

    /// An editor for the routine, or for a new one. `nil` until loaded.
    func editor(for routine: Routine?) -> RoutineEditorModel? {
        guard let settings, let catalog else { return nil }
        return RoutineEditorModel(
            routine: routine, newSortIndex: nextSortIndex, catalog: catalog, settings: settings,
            routines: routineRepository, exercises: exerciseRepository, now: now)
    }

    func duplicate(_ routine: Routine) async {
        await perform(.saveCopy(routine.copy(
            name: copyName(for: routine.name), sortIndex: nextSortIndex, updatedAt: now())))
    }

    func delete(_ routine: Routine) async { await perform(.delete(routine)) }

    func retry() async {
        guard let failure else { return }
        await perform(failure.action)
    }

    func dismissFailure() { failure = nil }

    func reorder(ids: [UUID]) async throws { try await routineRepository.reorder(ids: ids) }

    private func perform(_ action: Failure.Action) async {
        failure = nil
        do {
            switch action {
            case .saveCopy(let copy): try await routineRepository.save(copy)
            case .delete(let routine): try await routineRepository.delete(id: routine.id)
            }
        } catch {
            failure = Failure(action: action, message: error.localizedDescription)
        }
    }

    private var nextSortIndex: Int { (routines?.map(\.sortIndex).max() ?? -1) + 1 }

    private func copyName(for name: String) -> String {
        let taken = Set((routines ?? []).map(\.name))
        let first = "\(name) copy"
        guard taken.contains(first) else { return first }
        var number = 2
        while taken.contains("\(first) \(number)") { number += 1 }
        return "\(first) \(number)"
    }
}

extension Routine {
    /// A copy with new IDs all the way down, which backups require.
    func copy(name: String, sortIndex: Int, updatedAt: Date) -> Routine {
        Routine(
            name: name, notes: notes,
            exercises: exercises.map { exercise in
                RoutineExercise(
                    exerciseID: exercise.exerciseID, supersetGroup: exercise.supersetGroup,
                    restSeconds: exercise.restSeconds,
                    sets: exercise.sets.map { SetTemplate(kind: $0.kind, target: $0.target) })
            },
            sortIndex: sortIndex, updatedAt: updatedAt)
    }
}

extension [Exercise] {
    var byID: [UUID: Exercise] { Dictionary(map { ($0.id, $0) }) { first, _ in first } }
}

extension Optional<[UUID: Exercise]> {
    func name(of id: UUID) -> String { self?[id]?.name ?? "Unknown exercise" }
}
