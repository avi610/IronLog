import DesignSystem
import Domain
import Session
import SwiftUI

/// The next program session, routines, and an empty workout.
public struct TrainScreen: View {
    /// - Parameter onStart: the app starts the workout and handles one already in progress.
    public init(
        routines: any RoutineRepository, exercises: any ExerciseRepository, programs: any ProgramRepository,
        settings: any SettingsStore, onStart: @escaping (WorkoutStart) -> Void, onOpenSettings: @escaping () -> Void
    ) {}

    public var body: some View { Text("Train") }
}
