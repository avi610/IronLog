import DesignSystem
import Domain
import Session
import SwiftUI

/// What the summary says, worked out once so it can be tested.
struct SummaryContent: Equatable {
    struct Records: Equatable, Identifiable {
        var id: UUID
        var exercise: String
        var kinds: [PersonalRecord.Kind]
    }

    struct Change: Equatable, Identifiable {
        var id: UUID
        var exercise: String
        var text: String
    }

    var duration: String
    var volume: String
    var sets: String
    /// In workout order.
    var records: [Records]
    var changes: [Change]

    init(_ result: WorkoutSummaryResult, unit: WeightUnit, name: (UUID) -> String) {
        let start = result.workout.startedAt
        duration = Format.duration(from: start, to: start.addingTimeInterval(result.duration))
        volume = Format.volume(result.volumeKilograms, in: unit)
        sets = "\(result.completedSetCount)"

        var order: [UUID] = []
        for record in result.records where !order.contains(record.exerciseID) { order.append(record.exerciseID) }
        records = order.map { id in
            Records(id: id, exercise: name(id), kinds: result.records.filter { $0.exerciseID == id }.map(\.kind))
        }
        changes = result.programChanges.map { change in
            let (from, to) = (change.from.label(in: unit), change.to.label(in: unit))
            let text = switch change.reason {
            case .increased: "Up from \(from) to \(to)"
            case .held: "Stays at \(to)"
            case .deloaded: "Down from \(from) to \(to)"
            }
            return Change(id: change.id, exercise: name(change.exerciseID), text: text)
        }
    }
}

struct SummaryView: View {
    let workoutName: String
    let content: SummaryContent
    let isMissingRecords: Bool
    let onDone: () -> Void

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Workout complete").font(.largeTitle.bold()).accessibilityAddTraits(.isHeader)
                    Text(workoutName).font(.title3).foregroundStyle(Theme.textSecondary)
                }
                AdaptiveStack {
                    StatTile("Duration", value: content.duration)
                    StatTile("Volume", value: content.volume)
                    StatTile("Sets", value: content.sets)
                }
                .fixedSize(horizontal: false, vertical: true)

                if isMissingRecords {
                    ErrorBanner(
                        "Records couldn't be checked",
                        message: "The workout is saved, but past workouts could not be read.")
                }
                if !content.records.isEmpty {
                    section("Personal records") {
                        ForEach(content.records) { records in
                            VStack(alignment: .leading, spacing: 8) {
                                Text(records.exercise).font(.headline)
                                ForEach(records.kinds, id: \.self) { RecordBadge($0) }
                            }
                            .card()
                        }
                    }
                }
                if !content.changes.isEmpty {
                    section("Program weights") {
                        ForEach(content.changes) { change in
                            VStack(alignment: .leading, spacing: 4) {
                                Text(change.exercise).font(.headline)
                                Text(change.text).font(.number(.subheadline, weight: .medium)).foregroundStyle(Theme.textSecondary)
                            }
                            .card()
                            .accessibilityElement(children: .combine)
                        }
                    }
                }
            }
            .padding(Theme.spacing)
            .padding(.top, 16)
        }
        .screenContent()
        .safeAreaInset(edge: .bottom) {
            Button("Done", action: onDone).buttonStyle(.primary).padding(Theme.spacing).background(Theme.background)
        }
    }

    private func section(_ title: String, @ViewBuilder content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.title3.bold()).accessibilityAddTraits(.isHeader)
            content()
        }
    }
}
