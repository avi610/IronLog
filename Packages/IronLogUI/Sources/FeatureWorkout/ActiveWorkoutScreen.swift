import DesignSystem
import Domain
import Session
import SwiftUI

/// The workout in progress, then its summary once finished. Present it as a full-screen cover.
public struct ActiveWorkoutScreen: View {
    /// - Parameter onClose: minimised, discarded, or done with the summary.
    public init(
        session: ActiveWorkoutStore, exercises: any ExerciseRepository, settings: any SettingsStore,
        onClose: @escaping () -> Void
    ) {}

    public var body: some View { Text("Workout") }
}

/// The minimised workout, shown above the tab bar.
public struct ActiveWorkoutBar: View {
    public init(session: ActiveWorkoutStore, onOpen: @escaping () -> Void) {}

    public var body: some View { Text("Workout") }
}
