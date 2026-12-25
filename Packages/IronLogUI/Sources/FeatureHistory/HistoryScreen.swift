import DesignSystem
import Domain
import SwiftUI
import TestSupport

public struct HistoryScreen: View {
    private let workouts: any WorkoutRepository
    private let exercises: any ExerciseRepository
    private let routines: any RoutineRepository
    private let settings: any SettingsStore
    private let onRepeat: (Workout) -> Void
    @State private var model: HistoryListModel

    /// - Parameter onRepeat: the app starts the workout and handles one already in progress.
    public init(
        workouts: any WorkoutRepository, exercises: any ExerciseRepository, routines: any RoutineRepository,
        settings: any SettingsStore, onRepeat: @escaping (Workout) -> Void
    ) {
        self.workouts = workouts
        self.exercises = exercises
        self.routines = routines
        self.settings = settings
        self.onRepeat = onRepeat
        _model = State(initialValue: HistoryListModel(workouts: workouts, exercises: exercises, settings: settings))
    }

    public var body: some View {
        NavigationStack {
            content
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .screenContent()
                .navigationTitle("History")
                .navigationDestination(for: UUID.self) { id in
                    WorkoutDetailView(
                        model: WorkoutDetailModel(
                            workoutID: id, workouts: workouts, exercises: exercises, routines: routines,
                            settings: settings, now: { Date() }),
                        onRepeat: onRepeat)
                }
        }
        .task { await model.follow() }
        .onReceive(NotificationCenter.default.publisher(for: .NSSystemTimeZoneDidChange).receive(on: RunLoop.main)) { _ in
            model.rebuild()
        }
    }

    @ViewBuilder private var content: some View {
        if let months = model.months {
            if model.hasWorkouts {
                list(months)
            } else {
                EmptyState("No workouts yet", message: "Finished workouts appear here.", systemImage: "clock")
            }
        } else {
            // Loading takes a moment at most, so a spinner would only flash.
            Color.clear
        }
    }

    private func list(_ months: [HistoryMonth]) -> some View {
        List {
            ForEach(months) { month in
                Section(month.title) {
                    ForEach(month.rows) { row in
                        NavigationLink(value: row.id) { HistoryRow(row: row, unit: model.unit) }
                    }
                }
            }
            .listRowBackground(Theme.surface)
        }
        .scrollContentBackground(.hidden)
        .overlay {
            if months.isEmpty {
                EmptyState(
                    "No matches", message: "Try another workout or exercise name.", systemImage: "magnifyingglass")
            }
        }
        .searchable(text: $model.searchText, prompt: "Workouts and exercises")
        .autocorrectionDisabled()
    }
}

private struct HistoryRow: View {
    let row: HistoryMonth.Row
    let unit: WeightUnit

    @Environment(\.dynamicTypeSize) private var typeSize
    @ScaledMetric(relativeTo: .title2) private var dayWidth: CGFloat = 40

    var body: some View {
        let isLarge = typeSize.isAccessibilitySize
        let layout = isLarge
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
            : AnyLayout(HStackLayout(alignment: .top, spacing: 16))
        layout {
            day(isLarge: isLarge)
            VStack(alignment: .leading, spacing: 4) {
                Text(row.workout.name).font(.headline)
                Text(row.exerciseNames)
                    .font(.subheadline).foregroundStyle(Theme.textSecondary).lineLimit(isLarge ? 3 : 1)
                AdaptiveStack(spacing: isLarge ? 4 : 16) {
                    ForEach(numbers, id: \.self) { Text($0) }
                }
                .font(.number(.footnote, weight: .medium))
            }
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(
            ([row.workout.name, row.fullDate, row.exerciseNames] + numbers).filter { !$0.isEmpty }.joined(separator: ", "))
    }

    @ViewBuilder private func day(isLarge: Bool) -> some View {
        if isLarge {
            Text("\(row.weekday) \(row.day)").font(.number(.title2, weight: .bold))
        } else {
            VStack(spacing: 0) {
                Text(row.day).font(.number(.title2, weight: .bold))
                Text(row.weekday).font(.caption).foregroundStyle(Theme.textSecondary)
            }
            .lineLimit(1)
            .frame(width: dayWidth)
        }
    }

    private var numbers: [String] {
        [
            Format.duration(from: row.workout.startedAt, to: row.workout.endedAt),
            HistoryText.sets(row.workout.completedSetCount), Format.volume(row.workout.volumeKilograms, in: unit),
        ]
    }
}

#Preview("History") {
    let store = InMemoryStore(Fixtures.sampleContents)
    HistoryScreen(
        workouts: store.workouts, exercises: store.exercises, routines: store.routines, settings: store.settings
    ) { _ in }
    .themed()
}

#Preview("Empty") {
    let store = InMemoryStore()
    HistoryScreen(
        workouts: store.workouts, exercises: store.exercises, routines: store.routines, settings: store.settings
    ) { _ in }
    .themed()
}
