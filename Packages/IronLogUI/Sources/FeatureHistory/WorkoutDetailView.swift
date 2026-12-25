import DesignSystem
import Domain
import SwiftUI
import TestSupport

struct WorkoutDetailView: View {
    @State private var model: WorkoutDetailModel
    private let onRepeat: (Workout) -> Void

    @State private var editor: WorkoutEditor?
    @State private var isConfirmingDelete = false
    @State private var isNamingRoutine = false
    @State private var routineName = ""
    @Environment(\.dismiss) private var dismiss

    init(model: WorkoutDetailModel, onRepeat: @escaping (Workout) -> Void) {
        _model = State(initialValue: model)
        self.onRepeat = onRepeat
    }

    var body: some View {
        content
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .screenContent()
            .navigationTitle(model.workout?.name ?? "")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { if let workout = model.workout { toolbar(for: workout) } }
            .task { await model.follow() }
            .sheet(isPresented: Binding { editor != nil } set: { if !$0 { editor = nil } }) {
                if let editor { WorkoutEditorView(editor: editor, exercises: model.exercises).themed() }
            }
            .alert("Save as routine", isPresented: $isNamingRoutine) {
                TextField("Name", text: $routineName)
                Button("Cancel", role: .cancel) {}
                Button("Save") { Task { await model.saveAsRoutine(named: routineName) } }
            } message: {
                Text("The routine gets the same exercises and sets, with these reps and weights as targets.")
            }
            .confirmationDialog("Delete this workout?", isPresented: $isConfirmingDelete, titleVisibility: .visible) {
                Button("Delete workout", role: .destructive) {
                    Task { if await model.delete() { dismiss() } }
                }
            } message: {
                Text("This can't be undone.")
            }
    }

    @ViewBuilder private var content: some View {
        switch model.phase {
        case .loading:
            Color.clear
        case .missing:
            EmptyState("Workout not found", message: "It has been deleted.", systemImage: "clock")
        case .failed(let message):
            EmptyState(
                "Couldn't open the workout", message: message, systemImage: "exclamationmark.triangle",
                actionTitle: "Try again"
            ) { Task { await model.load() } }
        case .loaded(let workout):
            if let settings = model.settings { page(workout, unit: settings.unit) }
        }
    }

    @ToolbarContentBuilder private func toolbar(for workout: Workout) -> some ToolbarContent {
        ToolbarItem(placement: .topBarTrailing) {
            Menu("More", systemImage: "ellipsis") {
                Button("Save as routine", systemImage: "square.and.arrow.down") {
                    routineName = workout.name
                    isNamingRoutine = true
                }
                Button("Delete workout", systemImage: "trash", role: .destructive) { isConfirmingDelete = true }
            }
            .disabled(model.isBusy)
        }
        ToolbarItem(placement: .topBarTrailing) {
            Button("Edit") { edit(workout) }.disabled(model.isBusy || model.settings == nil)
        }
    }

    private func edit(_ workout: Workout) {
        guard let settings = model.settings else { return }
        editor = WorkoutEditor(
            workout: workout, catalog: model.catalog, appSettings: settings, workouts: model.workouts,
            exercises: model.exercises, settings: model.settingsStore, now: model.now)
    }

    // MARK: Page

    private func page(_ workout: Workout, unit: WeightUnit) -> some View {
        let supersets = supersetNames(in: workout.exercises)
        return ScrollView {
            VStack(alignment: .leading, spacing: Theme.spacing) {
                messages
                dates(workout)
                AdaptiveStack {
                    StatTile("Duration", value: Format.duration(from: workout.startedAt, to: workout.endedAt ?? workout.startedAt))
                    StatTile("Volume", value: Format.volume(model.volumeKilograms, in: unit))
                }
                .fixedSize(horizontal: false, vertical: true)
                if !workout.notes.isEmpty {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Notes").font(.subheadline).foregroundStyle(Theme.textSecondary)
                        Text(workout.notes)
                    }
                    .card()
                    .accessibilityElement(children: .combine)
                }
                ForEach(workout.exercises) { performed in
                    PerformedExerciseCard(
                        performed: performed, exercise: model.catalog[performed.exerciseID],
                        superset: performed.supersetGroup.flatMap { supersets[$0] }, records: model.records, unit: unit)
                }
                Button("Repeat workout", systemImage: "arrow.clockwise") { onRepeat(workout) }.buttonStyle(.primary)
            }
            .padding(Theme.spacing)
        }
    }

    @ViewBuilder private var messages: some View {
        if let problem = model.problem {
            ErrorBanner(problem.title, message: problem.message, onDismiss: model.dismissProblem)
        }
        if let message = model.recordsError {
            ErrorBanner("Couldn't check for records", message: message, actionTitle: "Try again") {
                Task { await model.load() }
            }
        }
        if let name = model.savedRoutineName {
            Label("“\(name)” is now in your routines.", systemImage: "checkmark.circle.fill")
                .font(.subheadline)
                .card()
        }
    }

    private func dates(_ workout: Workout) -> some View {
        let end = workout.endedAt ?? workout.startedAt
        return VStack(alignment: .leading, spacing: 2) {
            Text(workout.startedAt, format: .dateTime.weekday(.wide).day().month(.wide).year()).font(.headline)
            Group {
                if Calendar.current.isDate(end, inSameDayAs: workout.startedAt) {
                    Text((workout.startedAt..<max(end, workout.startedAt)).formatted(.interval.hour().minute()))
                } else {
                    Text((workout.startedAt..<max(end, workout.startedAt)).formatted(.interval.day().month().hour().minute()))
                }
            }
            .font(.subheadline).foregroundStyle(Theme.textSecondary)
        }
        .accessibilityElement(children: .combine)
    }
}

private struct PerformedExerciseCard: View {
    let performed: WorkoutExercise
    let exercise: Exercise?
    let superset: String?
    let records: [UUID: [PersonalRecord.Kind]]
    let unit: WeightUnit

    @Environment(\.dynamicTypeSize) private var typeSize
    @ScaledMetric private var labelWidth: CGFloat = 24

    var body: some View {
        let labels = SetLabel.labels(for: performed.sets)
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                if let superset { SupersetTag(name: superset) }
                Text(exercise?.name ?? HistoryText.unknownExercise).font(.title3.bold()).accessibilityAddTraits(.isHeader)
                if !performed.notes.isEmpty {
                    Text(performed.notes).font(.subheadline).foregroundStyle(Theme.textSecondary)
                }
            }
            ForEach(performed.sets) { set in
                row(set, label: labels[set.id] ?? SetLabel(short: "–", spoken: "Set"))
            }
        }
        .card()
    }

    private func row(_ set: SetEntry, label: SetLabel) -> some View {
        let badges = records[set.id] ?? []
        let details = details(of: set)
        return VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                Text(label.short).font(.number(.body)).foregroundStyle(Theme.textSecondary).frame(width: labelWidth)
                AdaptiveStack(spacing: typeSize.isAccessibilitySize ? 2 : 12) {
                    Text(HistoryText.performance(set, loadKind: exercise?.loadKind, unit: unit)).font(.number(.body))
                    if !details.isEmpty {
                        Text(details.joined(separator: ", ")).font(.subheadline).foregroundStyle(Theme.textSecondary)
                    }
                }
            }
            if !badges.isEmpty {
                VStack(alignment: .leading, spacing: 6) { ForEach(badges, id: \.self) { RecordBadge($0) } }
                    .padding(.leading, typeSize.isAccessibilitySize ? 0 : labelWidth + 12)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label.spoken)
        .accessibilityValue(
            ([HistoryText.spokenPerformance(set, loadKind: exercise?.loadKind, unit: unit)] + details
                + badges.map { "Personal record: \($0.title)" }).joined(separator: ", "))
    }

    private func details(of set: SetEntry) -> [String] {
        [
            set.kind == .working ? nil : set.kind.title, set.rpe.map(HistoryText.rpe), set.isCompleted ? nil : "Not done",
        ].compactMap(\.self)
    }
}

struct SupersetTag: View {
    let name: String

    var body: some View {
        Label(name, systemImage: "link").font(.caption.weight(.semibold)).foregroundStyle(Theme.textSecondary)
    }
}

#Preview {
    let store = InMemoryStore(Fixtures.sampleContents)
    NavigationStack {
        WorkoutDetailView(
            model: WorkoutDetailModel(
                workoutID: store.snapshot.workouts[0].id, workouts: store.workouts, exercises: store.exercises,
                routines: store.routines, settings: store.settings, now: { Fixtures.now }),
            onRepeat: { _ in })
    }
    .themed()
}
