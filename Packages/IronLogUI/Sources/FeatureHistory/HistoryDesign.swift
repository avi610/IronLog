// The approved design, on sample values. Rework it into the real screen, then delete this file.
import DesignSystem
import Domain
import SwiftUI

struct HistoryDesign: View {
    private let months: [(start: Date, workouts: [WorkoutSummary])]
    private let exerciseNames: [UUID: String]
    private let unit: WeightUnit

    init(workouts: [WorkoutSummary], exerciseNames: [UUID: String], unit: WeightUnit) {
        let calendar = Calendar.current
        let groups = Dictionary(grouping: workouts) {
            calendar.dateInterval(of: .month, for: $0.startedAt)?.start ?? $0.startedAt
        }
        months = groups.sorted { $0.key > $1.key }.map { ($0.key, $0.value) }
        self.exerciseNames = exerciseNames
        self.unit = unit
    }

    var body: some View {
        NavigationStack {
            List {
                ForEach(months, id: \.start) { month in
                    Section(month.start.formatted(.dateTime.month(.wide).year())) {
                        ForEach(month.workouts) { row($0) }
                    }
                }
                .listRowBackground(Theme.surface)
            }
            .scrollContentBackground(.hidden)
            .screenContent()
            .navigationTitle("History")
        }
    }

    private func row(_ workout: WorkoutSummary) -> some View {
        HStack(alignment: .top, spacing: 16) {
            VStack(spacing: 0) {
                Text(workout.startedAt, format: .dateTime.day()).font(.number(.title2, weight: .bold))
                Text(workout.startedAt, format: .dateTime.weekday(.abbreviated)).font(.caption).foregroundStyle(Theme.textSecondary)
            }
            .frame(width: 40)
            VStack(alignment: .leading, spacing: 4) {
                Text(workout.name).font(.headline)
                Text(workout.exerciseIDs.compactMap { exerciseNames[$0] }.joined(separator: ", "))
                    .font(.subheadline).foregroundStyle(Theme.textSecondary).lineLimit(1)
                HStack(spacing: 16) {
                    Text(Format.duration(from: workout.startedAt, to: workout.endedAt))
                    Text("\(workout.completedSetCount) sets")
                    Text(Format.volume(workout.volumeKilograms, in: unit))
                }
                .font(.number(.footnote, weight: .medium))
            }
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
    }
}
