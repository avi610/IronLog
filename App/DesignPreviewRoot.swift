import DesignSystem
import Domain
import FeatureHistory
import FeatureProgress
import FeaturePrograms
import FeatureRoutines
import FeatureWorkout
import SwiftUI
import TestSupport

/// Checkpoint 1 only: the main screens on sample data. Step 3 replaces this with the real app root.
/// Launch with `-tab history` or `-workout open` to jump to a screen.
struct DesignPreviewRoot: View {
    enum Tab: String { case train, programs, history, progress }

    @State private var tab = Tab(rawValue: UserDefaults.standard.string(forKey: "tab") ?? "") ?? .train
    @State private var isWorkoutOpen = UserDefaults.standard.string(forKey: "workout") == "open"
    @State private var workouts: [WorkoutSummary] = []
    @State private var benchSessions: [ExerciseSession] = []

    private let sample = DesignSample()
    private let unit = WeightUnit.kg

    var body: some View {
        TabView(selection: $tab) {
            SwiftUI.Tab("Train", systemImage: "dumbbell", value: Tab.train) {
                TrainScreen(
                    session: sample.planned, sessionContext: "5×5 Linear, week 3", routines: sample.routines,
                    exerciseNames: sample.names, unit: unit, onStart: { isWorkoutOpen = true })
            }
            SwiftUI.Tab("Programs", systemImage: "calendar", value: Tab.programs) { ProgramsScreen() }
            SwiftUI.Tab("History", systemImage: "clock", value: Tab.history) {
                HistoryScreen(workouts: workouts, exerciseNames: sample.names, unit: unit)
            }
            SwiftUI.Tab("Progress", systemImage: "chart.xyaxis.line", value: Tab.progress) {
                ExerciseProgressScreen(name: "Bench Press", sessions: benchSessions, unit: unit).id(benchSessions.count)
            }
        }
        .tabViewBottomAccessory {
            ActiveWorkoutBar(state: sample.active) { isWorkoutOpen = true }
        }
        .fullScreenCover(isPresented: $isWorkoutOpen) {
            ActiveWorkoutScreen(
                state: sample.active, exerciseNames: sample.names, previous: sample.previous, unit: unit
            ) { isWorkoutOpen = false }
            .themed()
        }
        .task {
            let store = InMemoryStore(sample.contents)
            benchSessions = (try? await store.workouts.history(exerciseID: Fixtures.bench.id, limit: nil)) ?? []
            for await summaries in store.workouts.observeCompleted() { workouts = summaries }
        }
    }
}

struct DesignSample {
    let contents = Fixtures.sampleContents
    let names = Dictionary(uniqueKeysWithValues: Fixtures.exercises.map { ($0.id, $0.name) })
    let routines: [Routine]
    let planned: PlannedSession
    let active: ActiveWorkoutState
    let previous: [UUID: SetEntry]

    init() {
        let lifts: [(Exercise, Double)] = [(Fixtures.squat, 100), (Fixtures.bench, 82.5), (Fixtures.row, 70)]
        let target = { (weight: Double) in SetTarget(reps: RepRange(5), weight: Weight(weight, .kg)) }
        planned = PlannedSession(programRunID: UUID(), name: "Workout A", exercises: lifts.map { lift, weight in
            WorkoutExercise(exerciseID: lift.id, sets: (0..<5).map { _ in SetEntry(target: target(weight)) })
        })
        routines = [
            Fixtures.pushRoutine,
            Routine(name: "Pull Day", exercises: [
                RoutineExercise(exerciseID: Fixtures.row.id), RoutineExercise(exerciseID: Fixtures.pullUp.id),
            ], updatedAt: Fixtures.now),
        ]

        let now = Date()
        let start = now.addingTimeInterval(-1_122)
        let exercises = lifts.prefix(2).enumerated().map { index, lift in
            var sets = [SetEntry(kind: .warmup, weight: Weight(lift.1 / 2, .kg), reps: 8, completedAt: index == 0 ? start : nil)]
            sets += (0..<5).map { number in
                SetEntry(target: target(lift.1), weight: Weight(lift.1, .kg), reps: 5, completedAt: index == 0 && number < 3 ? now : nil)
            }
            return WorkoutExercise(exerciseID: lift.0.id, restSeconds: 180, sets: sets)
        }
        previous = Dictionary(uniqueKeysWithValues: exercises.flatMap(\.sets).map { set in
            (set.id, SetEntry(weight: set.weight.map { Weight(kilograms: $0.kilograms - (set.kind == .warmup ? 0 : 2.5)) }, reps: set.reps))
        })
        active = ActiveWorkoutState(
            workout: Workout(name: "Workout A", startedAt: start, exercises: exercises),
            rest: RestTimer(setID: exercises[0].sets[3].id, startedAt: now, endsAt: now.addingTimeInterval(134)))
    }
}
