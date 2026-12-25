// The approved design, on sample values. Rework it into the real screen, then delete this file.
import DesignSystem
import Domain
import SwiftUI

struct TrainDesign: View {
    private let session: PlannedSession?
    private let sessionContext: String
    private let routines: [Routine]
    private let exerciseNames: [UUID: String]
    private let unit: WeightUnit
    private let onStart: () -> Void

    init(
        session: PlannedSession?, sessionContext: String, routines: [Routine],
        exerciseNames: [UUID: String], unit: WeightUnit, onStart: @escaping () -> Void
    ) {
        self.session = session
        self.sessionContext = sessionContext
        self.routines = routines
        self.exerciseNames = exerciseNames
        self.unit = unit
        self.onStart = onStart
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    if let session { nextSession(session) }
                    VStack(alignment: .leading, spacing: 12) {
                        Text("Routines").font(.title3.bold())
                        ForEach(routines) { routineRow($0) }
                    }
                    Button("Start empty workout", systemImage: "plus", action: onStart)
                        .buttonStyle(.bordered)
                        .actionColor()
                        .controlSize(.large)
                        .frame(maxWidth: .infinity)
                }
                .padding(Theme.spacing)
            }
            .screenContent()
            .navigationTitle("Train")
            .toolbar {
                Button("Settings", systemImage: "gearshape") {}
            }
        }
    }

    private func nextSession(_ session: PlannedSession) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 2) {
                Text(session.name).font(.title2.bold())
                Text(sessionContext).font(.subheadline).foregroundStyle(Theme.textSecondary)
            }
            VStack(spacing: 10) {
                ForEach(session.exercises) { exercise in
                    HStack(alignment: .firstTextBaseline) {
                        Text(exerciseNames[exercise.exerciseID] ?? "Unknown exercise")
                        Spacer()
                        Text(plan(for: exercise)).foregroundStyle(Theme.textSecondary)
                        Text(exercise.sets.first?.target?.weight?.label(in: unit) ?? "")
                            .font(.number(.body))
                            .frame(minWidth: 76, alignment: .trailing)
                    }
                }
            }
            Button(action: onStart) {
                Text("Start workout").font(.headline).foregroundStyle(Theme.onFill).frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .tint(Theme.accent)
        }
        .card()
    }

    private func plan(for exercise: WorkoutExercise) -> String {
        "\(exercise.sets.count) × \(exercise.sets.first?.target?.reps?.min ?? 0)"
    }

    private func routineRow(_ routine: Routine) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(routine.name).font(.headline)
                Text(routine.exercises.compactMap { exerciseNames[$0.exerciseID] }.joined(separator: ", "))
                    .font(.subheadline).foregroundStyle(Theme.textSecondary).lineLimit(1)
            }
            Spacer()
            Button("Start \(routine.name)", systemImage: "play.fill", action: onStart)
                .labelStyle(.iconOnly)
                .buttonStyle(.bordered)
                .buttonBorderShape(.circle)
                .actionColor()
        }
        .card()
    }
}
