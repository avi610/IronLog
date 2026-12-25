import DesignSystem
import Domain
import SwiftUI

/// Searches the catalog and returns the chosen exercises in the order they were tapped.
/// Present it as a sheet. It dismisses itself after `onPick`, or when cancelled.
public struct ExercisePickerView: View {
    public enum Selection: Sendable { case single, multiple }

    public init(exercises: any ExerciseRepository, selection: Selection, onPick: @escaping ([UUID]) -> Void) {}

    public var body: some View { Text("Exercise picker") }
}
