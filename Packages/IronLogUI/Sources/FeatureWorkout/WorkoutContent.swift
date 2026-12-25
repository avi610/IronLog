import DesignSystem
import Domain
import Session
import SwiftUI

/// Something to ask before going ahead.
enum WorkoutQuestion: Hashable {
    case finish(unchecked: Int), nothingChecked, discard, deleteSet(UUID), removeExercise(UUID)

    var title: String {
        switch self {
        case .finish: "Finish workout?"
        case .nothingChecked: "No sets are checked"
        case .discard: "Discard workout?"
        case .deleteSet: "Delete this set?"
        case .removeExercise: "Remove this exercise?"
        }
    }

    var message: String {
        switch self {
        case .finish(let count):
            count == 1 ? "1 unchecked set will be dropped." : "\(count) unchecked sets will be dropped."
        case .nothingChecked: "Check at least one set to finish, or discard the workout."
        case .discard: "Everything logged in this workout will be deleted. This can't be undone."
        case .deleteSet: "This can't be undone."
        case .removeExercise: "Its sets will be deleted too. This can't be undone."
        }
    }
}

/// The workout in progress.
struct WorkoutContent: View {
    let model: WorkoutModel
    let workout: Workout
    let rest: RestTimer?
    let onClose: () -> Void

    @State private var sheet: WorkoutSheet?
    @State private var question: WorkoutQuestion?
    @Environment(\.dynamicTypeSize) private var typeSize

    private var session: ActiveWorkoutStore { model.session }

    var body: some View {
        NavigationStack {
            ScrollViewReader { proxy in
                ScrollView { content }
                    .screenContent()
                    .safeAreaInset(edge: .top, spacing: 0) { banner }
                    .safeAreaInset(edge: .bottom, spacing: 0) {
                        bottomBar.onGeometryChange(for: CGFloat.self, of: \.size.height) { _ in showFocus(proxy) }
                    }
                    .onChange(of: model.pad?.field) { showFocus(proxy) }
                    .onChange(of: model.newExerciseID) { _, id in
                        if let id { withAnimation { proxy.scrollTo(id, anchor: .top) } }
                    }
            }
            .navigationTitle(workout.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { toolbar }
        }
        .disabled(session.isClosing || model.isEnding)
        .sheet(item: $sheet) { WorkoutSheetView(model: model, sheet: $0).themed() }
        .alert(question?.title ?? "", isPresented: isAsking, presenting: question) { answers($0) } message: { Text($0.message) }
    }

    private func showFocus(_ proxy: ScrollViewProxy) {
        guard let id = model.pad?.field.setID else { return }
        withAnimation(.snappy) { proxy.scrollTo(id, anchor: .center) }
    }

    // MARK: Content

    private var content: some View {
        VStack(spacing: 16) {
            if !workout.notes.isEmpty {
                Button { open(.workoutNote) } label: {
                    Text(workout.notes)
                        .font(.subheadline).foregroundStyle(Theme.textSecondary)
                        .multilineTextAlignment(.leading)
                        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Workout note: \(workout.notes)")
                .accessibilityHint("Edits the note")
            }
            if workout.exercises.isEmpty {
                EmptyState(
                    "No exercises yet", message: "Add the first one to start logging.", systemImage: "dumbbell",
                    actionTitle: "Add exercise"
                ) { open(.addExercises) }
            } else {
                ForEach(WorkoutLayout.blocks(workout.exercises)) { block in
                    ExerciseBlockCard(model: model, block: block, sheet: sheetBinding, question: questionBinding)
                }
                Button("Add exercise", systemImage: "plus") { open(.addExercises) }
                    .buttonStyle(.secondary(.fullWidth))
            }
            if workout.notes.isEmpty {
                Button("Add workout note", systemImage: "note.text") { open(.workoutNote) }
                    .buttonStyle(.secondary(.fullWidth))
            }
            Button("Discard workout", role: .destructive) { ask(.discard) }
                .buttonStyle(.secondary(.fullWidth))
                .padding(.top, 16)
        }
        .padding(Theme.spacing)
    }

    @ViewBuilder private var bottomBar: some View {
        if let pad = model.pad {
            NumberPad(
                entry: Binding { model.pad?.entry ?? pad.entry } set: { model.type($0) },
                onNext: model.nextField == nil ? nil : { model.focusNext() },
                onDone: { withAnimation(.snappy) { model.closePad() } }
            )
            .transition(.move(edge: .bottom))
        } else {
            WhileResting(rest: rest) { seconds in
                RestBar(
                    secondsLeft: seconds, onExtend: { session.adjustRest(by: 15) },
                    onSkip: { withAnimation(.snappy) { session.skipRest() } })
            } otherwise: {
                EmptyView()
            }
        }
    }

    // MARK: Toolbar

    @ToolbarContentBuilder private var toolbar: some ToolbarContent {
        ToolbarItem(placement: .topBarLeading) {
            Button("Minimise", systemImage: "chevron.down", action: onClose)
        }
        ToolbarItem(placement: .principal) {
            Button { open(.name) } label: {
                VStack(spacing: 0) {
                    Text(workout.name).font(.headline).foregroundStyle(Theme.text).lineLimit(1)
                    time.font(.number(.caption, weight: .medium)).foregroundStyle(Theme.textSecondary)
                }
                .frame(minHeight: 44)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityElement(children: .combine)
            .accessibilityHint("Edits the name")
        }
        ToolbarItem(placement: .confirmationAction) {
            Button("Finish", action: finish)
        }
    }

    /// The pad takes the rest bar's place, so the countdown moves up here while typing.
    @ViewBuilder private var time: some View {
        WhileResting(rest: model.pad == nil ? nil : rest) { seconds in
            Text("Rest \(Clock.text(seconds))")
                .foregroundStyle(Theme.accent)
                .accessibilityLabel("Rest")
                .accessibilityValue("\(Clock.spoken(seconds)) left")
        } otherwise: {
            ElapsedTime(startedAt: workout.startedAt)
        }
    }

    // MARK: Problems

    @ViewBuilder private var banner: some View {
        // At the largest sizes there is only room for the focused set and the pad.
        if model.pad == nil || !typeSize.isAccessibilitySize {
            Group {
                switch (model.problem, session.lastError) {
                case (.finishFailed(let message), _):
                    ErrorBanner(
                        "The workout isn't finished", message: message, actionTitle: "Try again", action: endWorkout,
                        onDismiss: model.dismissProblem)
                case (.discardFailed(let message), _):
                    ErrorBanner("The workout wasn't discarded", message: message, onDismiss: model.dismissProblem)
                case (.incompleteSet, _):
                    ErrorBanner(
                        "A checked set is incomplete", message: "Enter its reps or time, or uncheck it. Then finish.",
                        onDismiss: model.dismissProblem)
                case (nil, .saveFailed?):
                    ErrorBanner(
                        "Changes aren't saved", message: session.lastError?.localizedDescription, actionTitle: "Try again",
                        action: { Task { await session.flush() } }, onDismiss: session.dismissError)
                case (nil, let error?):
                    ErrorBanner("Something is missing", message: error.localizedDescription, onDismiss: session.dismissError)
                case (nil, nil):
                    EmptyView()
                }
            }
            .padding(.horizontal, Theme.spacing)
            .padding(.vertical, 8)
        }
    }

    // MARK: Actions

    private var sheetBinding: Binding<WorkoutSheet?> { Binding { sheet } set: { if let new = $0 { open(new) } } }
    private var questionBinding: Binding<WorkoutQuestion?> { Binding { question } set: { if let new = $0 { ask(new) } } }
    private var isAsking: Binding<Bool> { Binding { question != nil } set: { if !$0 { question = nil } } }

    private func open(_ next: WorkoutSheet) {
        model.closePad()
        sheet = next
    }

    private func ask(_ next: WorkoutQuestion) {
        model.closePad()
        question = next
    }

    private func finish() {
        switch model.finishStep {
        case .finish: endWorkout()
        case .confirm(let count): ask(.finish(unchecked: count))
        case .nothingChecked: ask(.nothingChecked)
        case .fix(let field): model.showIncompleteSet(field)
        }
    }

    private func endWorkout() {
        Task { await model.finish() }
    }

    private func discard() {
        Task { if await model.discard() { onClose() } }
    }

    @ViewBuilder private func answers(_ question: WorkoutQuestion) -> some View {
        switch question {
        case .finish:
            Button("Finish", action: endWorkout)
            Button("Keep going", role: .cancel) {}
        case .nothingChecked, .discard:
            Button("Discard workout", role: .destructive, action: discard)
            Button("Keep going", role: .cancel) {}
        case .deleteSet(let id):
            Button("Delete set", role: .destructive) { withAnimation(.snappy) { session.removeSet(id: id) } }
            Button("Cancel", role: .cancel) {}
        case .removeExercise(let id):
            Button("Remove exercise", role: .destructive) { withAnimation(.snappy) { session.removeExercise(id: id) } }
            Button("Cancel", role: .cancel) {}
        }
    }
}
