import DesignSystem
import Domain
import Foundation
import Observation

/// One month of the history list, with its text ready to show.
struct HistoryMonth: Identifiable, Equatable {
    struct Row: Identifiable, Equatable {
        var id: UUID { workout.id }
        var workout: WorkoutSummary
        var day: String
        var weekday: String
        /// Read by VoiceOver in place of `day` and `weekday`.
        var fullDate: String
        var exerciseNames: String
    }

    /// The first moment of the month.
    var id: Date
    var title: String
    var rows: [Row]
}

/// Follows the saved workouts and keeps them grouped and filtered for the list.
@MainActor
@Observable
final class HistoryListModel {
    /// `nil` until everything the list needs has arrived.
    private(set) var months: [HistoryMonth]?
    private(set) var unit = WeightUnit.kg
    var searchText = "" {
        didSet { if searchText != oldValue { rebuild() } }
    }

    var hasWorkouts: Bool { workouts?.isEmpty == false }

    private var workouts: [WorkoutSummary]?
    private var exerciseNames: [UUID: String]?
    private var hasSettings = false

    private let workoutRepository: any WorkoutRepository
    private let exerciseRepository: any ExerciseRepository
    private let settingsStore: any SettingsStore
    private let calendar: () -> Calendar

    init(
        workouts: any WorkoutRepository, exercises: any ExerciseRepository, settings: any SettingsStore,
        calendar: @escaping () -> Calendar = { .current }
    ) {
        workoutRepository = workouts
        exerciseRepository = exercises
        settingsStore = settings
        self.calendar = calendar
    }

    /// Runs until the surrounding task is cancelled.
    func follow() async {
        async let workouts: Void = followWorkouts()
        async let exercises: Void = followExercises()
        async let settings: Void = followSettings()
        _ = await (workouts, exercises, settings)
    }

    /// Call when the time zone changes: a workout near midnight can move to another day or month.
    func rebuild() {
        guard let workouts, let exerciseNames, hasSettings else { return }
        let found = HistorySearch.filter(workouts, exerciseNames: exerciseNames, matching: searchText)
        months = Self.months(found, exerciseNames: exerciseNames, calendar: calendar())
    }

    private func followWorkouts() async {
        for await value in workoutRepository.observeCompleted() {
            workouts = value
            rebuild()
        }
    }

    private func followExercises() async {
        for await value in exerciseRepository.observeAll() {
            exerciseNames = Dictionary(value.map { ($0.id, $0.name) }) { first, _ in first }
            rebuild()
        }
    }

    private func followSettings() async {
        for await value in settingsStore.observe() {
            unit = value.unit
            guard !hasSettings else { continue }
            hasSettings = true
            rebuild()
        }
    }

    /// Newest month first, and newest first within each month.
    nonisolated static func months(
        _ workouts: [WorkoutSummary], exerciseNames: [UUID: String], calendar: Calendar
    ) -> [HistoryMonth] {
        let base = Date.FormatStyle(
            locale: calendar.locale ?? .current, calendar: calendar, timeZone: calendar.timeZone)
        let title = base.month(.wide).year()
        let day = base.day()
        let weekday = base.weekday(.abbreviated)
        let fullDate = base.weekday(.wide).day().month(.wide)

        var result: [HistoryMonth] = []
        for workout in workouts.sorted(by: { $0.startedAt > $1.startedAt }) {
            let start = calendar.dateInterval(of: .month, for: workout.startedAt)?.start ?? workout.startedAt
            if result.last?.id != start {
                result.append(HistoryMonth(id: start, title: workout.startedAt.formatted(title), rows: []))
            }
            var seen: Set<UUID> = []
            result[result.count - 1].rows.append(
                HistoryMonth.Row(
                    workout: workout, day: workout.startedAt.formatted(day),
                    weekday: workout.startedAt.formatted(weekday), fullDate: workout.startedAt.formatted(fullDate),
                    exerciseNames: workout.exerciseIDs.filter { seen.insert($0).inserted }
                        .map { exerciseNames[$0] ?? HistoryText.unknownExercise }.joined(separator: ", ")))
        }
        return result
    }
}

enum HistorySearch {
    /// Keeps workouts where every typed word is in the workout's name or in one of its exercises' names.
    static func filter(
        _ workouts: [WorkoutSummary], exerciseNames: [UUID: String], matching text: String
    ) -> [WorkoutSummary] {
        // Looking exercises up once per word keeps typing fast with a long history.
        let words = text.split(whereSeparator: \.isWhitespace).map { word in
            (word, Set(exerciseNames.filter { $0.value.localizedStandardContains(word) }.keys))
        }
        guard !words.isEmpty else { return workouts }
        return workouts.filter { workout in
            words.allSatisfy { word, exerciseIDs in
                workout.name.localizedStandardContains(word) || workout.exerciseIDs.contains(where: exerciseIDs.contains)
            }
        }
    }
}
