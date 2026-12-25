import DesignSystem
import Domain
import Programs
import Session
import SwiftUI
import TestSupport

/// The next program session, routines, and an empty workout.
public struct TrainScreen: View {
    @State private var model: TrainModel
    @State private var editor: RoutineEditorModel?
    @State private var isReordering = false
    @State private var deleting: Routine?
    @Environment(\.dynamicTypeSize) private var typeSize
    private let onStart: (WorkoutStart) -> Void
    private let onOpenSettings: () -> Void

    /// - Parameter onStart: the app starts the workout and handles one already in progress.
    public init(
        routines: any RoutineRepository, exercises: any ExerciseRepository, programs: any ProgramRepository,
        settings: any SettingsStore, onStart: @escaping (WorkoutStart) -> Void, onOpenSettings: @escaping () -> Void
    ) {
        _model = State(initialValue: TrainModel(
            routines: routines, exercises: exercises, programs: programs, settings: settings, now: { Date() }))
        self.onStart = onStart
        self.onOpenSettings = onOpenSettings
    }

    public var body: some View {
        NavigationStack {
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 24) {
                        if let failure = model.failure {
                            ErrorBanner(
                                failure.title, message: failure.message, actionTitle: "Try again",
                                action: { Task { await model.retry() } }, onDismiss: model.dismissFailure)
                        }
                        if model.isLoaded { content }
                    }
                    .padding(Theme.spacing)
                    .id("content")
                }
                // The banner is at the top, which may be scrolled away.
                .onChange(of: model.failure) { _, failure in
                    if failure != nil { withAnimation { proxy.scrollTo("content", anchor: .top) } }
                }
            }
            .screenContent()
            .navigationTitle("Train")
            .toolbar { Button("Settings", systemImage: "gearshape", action: onOpenSettings) }
        }
        .task { await model.observe() }
        .sheet(item: $editor) { RoutineEditorView(model: $0).themed() }
        .sheet(isPresented: $isReordering) {
            RoutineReorderSheet(
                items: (model.routines ?? []).map {
                    ReorderItem(id: $0.id, title: $0.name, detail: model.exerciseNames(in: $0))
                },
                onSave: model.reorder
            )
            .themed()
        }
    }

    @ViewBuilder private var content: some View {
        if let session = model.nextSession, let card = model.sessionCard {
            SessionCard(content: card) { onStart(.program(session.planned)) }
        }
        routines(model.routines ?? [])
        Button("Start empty workout", systemImage: "plus") { onStart(.empty(name: model.emptyWorkoutName)) }
            .buttonStyle(.secondary(.fullWidth))
    }

    @ViewBuilder private func routines(_ routines: [Routine]) -> some View {
        if routines.isEmpty {
            EmptyState(
                "No routines yet",
                message: "A routine is a list of exercises and sets to do together. Create one, then start it with one tap.",
                systemImage: "list.bullet.clipboard", actionTitle: "Create routine", action: { edit(nil) })
        } else {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text("Routines").font(.title3.bold()).accessibilityAddTraits(.isHeader)
                    Spacer()
                    Button("New routine", systemImage: "plus") { edit(nil) }
                        .labelStyle(.iconOnly).buttonStyle(.secondary(.circle))
                }
                ForEach(routines) { row($0, canReorder: routines.count > 1) }
            }
        }
    }

    private func row(_ routine: Routine, canReorder: Bool) -> some View {
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 12)) : AnyLayout(HStackLayout(spacing: 8))
        return layout {
            Button { edit(routine) } label: {
                VStack(alignment: .leading, spacing: 2) {
                    Text(routine.name).font(.headline).foregroundStyle(Theme.text)
                    Text(model.exerciseNames(in: routine))
                        .font(.subheadline).foregroundStyle(Theme.textSecondary)
                        .lineLimit(typeSize.isAccessibilitySize ? nil : 2)
                }
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityHint("Edits the routine")
            HStack(spacing: 8) {
                menu(for: routine, canReorder: canReorder)
                Button("Start \(routine.name)", systemImage: "play.fill") { onStart(.routine(routine)) }
                    .labelStyle(.iconOnly).buttonStyle(.secondary(.circle))
            }
        }
        .card()
    }

    private func menu(for routine: Routine, canReorder: Bool) -> some View {
        Menu {
            Button("Edit", systemImage: "pencil") { edit(routine) }
            Button("Duplicate", systemImage: "plus.square.on.square") { Task { await model.duplicate(routine) } }
            if canReorder {
                Button("Reorder routines", systemImage: "arrow.up.arrow.down") { isReordering = true }
            }
            Button("Delete", systemImage: "trash", role: .destructive) { deleting = routine }
        } label: {
            OptionsLabel()
        }
        .accessibilityLabel("Options for \(routine.name)")
        .confirmationDialog(
            "Delete “\(routine.name)”?",
            isPresented: Binding { deleting?.id == routine.id } set: { if !$0 { deleting = nil } },
            titleVisibility: .visible
        ) {
            Button("Delete routine", role: .destructive) { Task { await model.delete(routine) } }
        } message: {
            Text("Workouts you did with it stay in your history.")
        }
    }

    private func edit(_ routine: Routine?) { editor = model.editor(for: routine) }
}

/// The "…" that opens a menu.
struct OptionsLabel: View {
    var body: some View {
        Image(systemName: "ellipsis")
            .font(.body.weight(.semibold))
            .foregroundStyle(Theme.textSecondary)
            .frame(minWidth: 44, minHeight: 44)
            .contentShape(.rect)
    }
}

#Preview("Routines and program") {
    var contents = Fixtures.sampleContents
    contents.runs = [BuiltInPrograms.makeRun(
        definition: BuiltInPrograms.fiveByFive,
        startingWeights: [BuiltInExerciseID.backSquat: Weight(100, .kg), BuiltInExerciseID.benchPress: Weight(80, .kg)],
        unit: .kg, startedAt: Fixtures.now)]
    let store = InMemoryStore(contents)
    return TrainScreen(
        routines: store.routines, exercises: store.exercises, programs: store.programs, settings: store.settings,
        onStart: { _ in }, onOpenSettings: {}
    )
    .themed()
}

#Preview("First time") {
    let store = InMemoryStore()
    TrainScreen(
        routines: store.routines, exercises: store.exercises, programs: store.programs, settings: store.settings,
        onStart: { _ in }, onOpenSettings: {}
    )
    .themed()
}
