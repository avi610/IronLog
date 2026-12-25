import DesignSystem
import Domain
import SwiftUI

public struct HistoryScreen: View {
    /// - Parameter onRepeat: the app starts the workout and handles one already in progress.
    public init(
        workouts: any WorkoutRepository, exercises: any ExerciseRepository, routines: any RoutineRepository,
        settings: any SettingsStore, onRepeat: @escaping (Workout) -> Void
    ) {}

    public var body: some View { Text("History") }
}
