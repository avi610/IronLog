// The approved design, on sample values. Rework it into the real screen, then delete this file.
import DesignSystem
import Domain
import SwiftUI

/// Design version: holds its own state. Step 3 connects it to `ActiveWorkoutStore`.
struct ActiveWorkoutDesign: View {
    @State private var workout: Workout
    @State private var rest: RestTimer?
    private let exerciseNames: [UUID: String]
    private let previous: [UUID: SetEntry]
    private let unit: WeightUnit
    private let onMinimise: () -> Void

    init(
        state: ActiveWorkoutState, exerciseNames: [UUID: String], previous: [UUID: SetEntry],
        unit: WeightUnit, onMinimise: @escaping () -> Void
    ) {
        _workout = State(initialValue: state.workout)
        _rest = State(initialValue: state.rest)
        self.exerciseNames = exerciseNames
        self.previous = previous
        self.unit = unit
        self.onMinimise = onMinimise
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    ForEach($workout.exercises) { $exercise in exerciseCard($exercise) }
                    Button("Add exercise", systemImage: "plus") {}
                        .buttonStyle(.bordered)
                        .actionColor()
                        .controlSize(.large)
                }
                .padding(Theme.spacing)
            }
            .screenContent()
            .safeAreaInset(edge: .bottom) {
                if let rest { RestBar(rest: rest, onExtend: extendRest, onSkip: { self.rest = nil }) }
            }
            .navigationTitle(workout.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Minimise", systemImage: "chevron.down", action: onMinimise)
                }
                ToolbarItem(placement: .principal) {
                    VStack(spacing: 0) {
                        Text(workout.name).font(.headline).foregroundStyle(Theme.text)
                        Text(workout.startedAt, style: .timer)
                            .font(.number(.caption, weight: .medium)).foregroundStyle(Theme.textSecondary)
                    }
                }
                ToolbarItem(placement: .confirmationAction) { Button("Finish") {} }
            }
        }
    }

    private func exerciseCard(_ exercise: Binding<WorkoutExercise>) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(exerciseNames[exercise.wrappedValue.exerciseID] ?? "Unknown exercise").font(.title3.bold())
                Spacer()
                Button("Exercise options", systemImage: "ellipsis") {}
                    .labelStyle(.iconOnly).foregroundStyle(Theme.textSecondary)
            }
            HStack(spacing: 8) {
                Text("Set").frame(width: 28)
                Text("Previous").frame(maxWidth: .infinity, alignment: .leading)
                Text(unit.rawValue).frame(width: 72)
                Text("Reps").frame(width: 56)
                Color.clear.frame(width: 44, height: 1)
            }
            .font(.caption).foregroundStyle(Theme.textSecondary)
            ForEach(Array(exercise.wrappedValue.sets.enumerated()), id: \.element.id) { index, set in
                SetRow(
                    label: label(for: index, in: exercise.wrappedValue.sets),
                    set: set, previous: previous[set.id], unit: unit
                ) {
                    toggle(exercise.sets[index], restSeconds: exercise.wrappedValue.restSeconds)
                }
            }
            Button("Add set", systemImage: "plus") {
                var copy = SetEntry()
                if let last = exercise.wrappedValue.sets.last {
                    copy = SetEntry(target: last.target, weight: last.weight, reps: last.reps)
                }
                exercise.wrappedValue.sets.append(copy)
            }
            .font(.subheadline.weight(.medium))
            .actionColor()
            .frame(maxWidth: .infinity)
        }
        .card()
    }

    private func label(for index: Int, in sets: [SetEntry]) -> String {
        guard sets[index].kind != .warmup else { return "W" }
        return "\(sets[...index].count { $0.kind != .warmup })"
    }

    private func toggle(_ set: Binding<SetEntry>, restSeconds: Int) {
        withAnimation(.snappy) {
            if set.wrappedValue.isCompleted {
                set.wrappedValue.completedAt = nil
                if rest?.setID == set.wrappedValue.id { rest = nil }
            } else {
                let now = Date()
                set.wrappedValue.completedAt = now
                rest = RestTimer(setID: set.wrappedValue.id, startedAt: now, endsAt: now.addingTimeInterval(Double(restSeconds)))
            }
        }
    }

    private func extendRest() {
        rest?.endsAt.addTimeInterval(15)
    }
}

struct SetRow: View {
    let label: String
    let set: SetEntry
    let previous: SetEntry?
    let unit: WeightUnit
    let onToggle: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            Text(label).font(.number(.body)).foregroundStyle(Theme.textSecondary).frame(width: 28)
            Text(previousText).font(.number(.subheadline, weight: .regular)).foregroundStyle(Theme.textSecondary)
                .frame(maxWidth: .infinity, alignment: .leading)
            field(set.weight?.text(in: unit) ?? "–", width: 72)
            field(set.reps.map(String.init) ?? "–", width: 56)
            Button(action: onToggle) {
                Image(systemName: "checkmark")
                    .font(.headline)
                    .foregroundStyle(set.isCompleted ? Theme.onFill : Theme.textSecondary)
                    .frame(width: 44, height: 44)
                    .background(set.isCompleted ? Theme.done : Theme.field, in: .rect(cornerRadius: Theme.fieldRadius))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Set \(label)")
            .accessibilityValue(set.isCompleted ? "Done" : "Not done")
            .sensoryFeedback(.success, trigger: set.isCompleted) { _, done in done }
        }
    }

    private var previousText: String {
        guard let previous, let weight = previous.weight, let reps = previous.reps else { return "–" }
        return "\(weight.text(in: unit)) × \(reps)"
    }

    private func field(_ text: String, width: CGFloat) -> some View {
        Text(text)
            .font(.number(.title3))
            .frame(width: width, height: 44)
            .background(set.isCompleted ? .clear : Theme.field, in: .rect(cornerRadius: Theme.fieldRadius))
    }
}

struct RestBar: View {
    let rest: RestTimer
    let onExtend: () -> Void
    let onSkip: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 0) {
                Text("Rest").font(.caption).foregroundStyle(Theme.textSecondary)
                Text(timerInterval: rest.startedAt...rest.endsAt, countsDown: true)
                    .font(.number(.title, weight: .bold)).foregroundStyle(Theme.text)
            }
            Spacer()
            Button("+15 s", action: onExtend).buttonStyle(.bordered)
            Button("Skip", action: onSkip).buttonStyle(.bordered)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
        .background(Theme.surface, in: .rect(cornerRadius: 26))
        .overlay { RoundedRectangle(cornerRadius: 26).strokeBorder(Theme.line) }
        .shadow(color: .black.opacity(0.18), radius: 16, y: 6)
        .padding(.horizontal, Theme.spacing)
    }
}

/// The minimised workout, shown above the tab bar.
struct ActiveWorkoutBarDesign: View {
    private let state: ActiveWorkoutState
    private let onOpen: () -> Void

    init(state: ActiveWorkoutState, onOpen: @escaping () -> Void) {
        self.state = state
        self.onOpen = onOpen
    }

    var body: some View {
        Button(action: onOpen) {
            HStack {
                Text(state.workout.name).font(.subheadline.weight(.semibold))
                Spacer()
                Text(state.workout.startedAt, style: .timer)
                    .font(.number(.subheadline)).multilineTextAlignment(.trailing)
                Image(systemName: "chevron.up").foregroundStyle(Theme.textSecondary)
            }
            .padding(.horizontal)
            .foregroundStyle(Theme.text)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityHint("Opens the workout in progress")
    }
}
