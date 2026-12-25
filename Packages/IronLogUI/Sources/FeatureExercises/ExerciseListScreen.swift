import DesignSystem
import Domain
import SwiftUI

/// Browse, create, edit and archive exercises.
public struct ExerciseListScreen: View {
    public init(exercises: any ExerciseRepository) {}

    public var body: some View { Text("Exercises") }
}
