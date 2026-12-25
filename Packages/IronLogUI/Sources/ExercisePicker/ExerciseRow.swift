import DesignSystem
import Domain
import SwiftUI

/// An exercise's name, muscle and equipment.
package struct ExerciseRow: View {
    private let exercise: Exercise

    package init(_ exercise: Exercise) { self.exercise = exercise }

    package var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(exercise.name).font(.body.weight(.medium)).foregroundStyle(Theme.text)
            Text(details).font(.subheadline).foregroundStyle(Theme.textSecondary)
        }
        .multilineTextAlignment(.leading)
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
        .contentShape(.rect)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(exercise.name), \(details)")
    }

    private var details: String {
        var parts = [exercise.primaryMuscle.displayName, exercise.equipment.displayName]
        if exercise.isCustom { parts.append("Custom") }
        if exercise.isArchived { parts.append("Archived") }
        return parts.joined(separator: " · ")
    }
}
