import DesignSystem
import Domain
import Session
import SwiftUI
import TestSupport
import UIKit

/// The workout in progress, then its summary once finished. Present it as a full-screen cover.
public struct ActiveWorkoutScreen: View {
    @State private var model: WorkoutModel
    @State private var isAskingToDiscard = false
    /// The setting to put back when the screen closes.
    @State private var couldScreenSleep = true
    private let onClose: () -> Void

    /// - Parameter onClose: minimised, discarded, or done with the summary.
    public init(
        session: ActiveWorkoutStore, exercises: any ExerciseRepository, settings: any SettingsStore,
        onClose: @escaping () -> Void
    ) {
        _model = State(initialValue: WorkoutModel(session: session, exercises: exercises, settings: settings))
        self.onClose = onClose
    }

    public var body: some View {
        content
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            // Not `screenContent()`: its text colour would also replace the accent on toolbar buttons.
            .background(Theme.background)
            .task { await model.observe() }
            .onAppear {
                couldScreenSleep = !UIApplication.shared.isIdleTimerDisabled
                UIApplication.shared.isIdleTimerDisabled = true
            }
            .onDisappear { UIApplication.shared.isIdleTimerDisabled = !couldScreenSleep }
    }

    @ViewBuilder private var content: some View {
        if let settings = model.settings, model.catalog != nil {
            if let summary = model.summary {
                SummaryView(
                    workoutName: summary.workout.name,
                    content: SummaryContent(summary, unit: settings.unit, name: model.name(of:)),
                    isMissingRecords: model.isMissingRecords, onDone: onClose)
            } else if let state = model.session.state {
                WorkoutContent(model: model, workout: state.workout, rest: state.rest, onClose: onClose)
            } else if case .loadFailed = model.session.lastError {
                loadFailure
            } else if model.isEnding || model.isDiscarded {
                // On the way to the summary, or closing.
                Color.clear
            } else {
                EmptyState(
                    "No workout in progress", message: "Start one from the Train tab.", systemImage: "dumbbell",
                    actionTitle: "Close", action: onClose
                )
                .screenContent()
            }
        } else {
            Color.clear
        }
    }

    private var loadFailure: some View {
        VStack(spacing: 0) {
            EmptyState(
                "The workout couldn't be opened", message: model.session.lastError?.localizedDescription ?? "",
                systemImage: "exclamationmark.triangle", actionTitle: "Try again"
            ) { Task { await model.session.restore() } }
            VStack(spacing: 8) {
                if case .discardFailed(let message) = model.problem {
                    ErrorBanner("The workout wasn't discarded", message: message, onDismiss: model.dismissProblem)
                }
                Button("Discard workout", role: .destructive) { isAskingToDiscard = true }
                Button("Close", action: onClose)
            }
            .buttonStyle(.secondary(.fullWidth))
            .padding(Theme.spacing)
        }
        .screenContent()
        .alert(WorkoutQuestion.discard.title, isPresented: $isAskingToDiscard) {
            Button("Discard workout", role: .destructive) { Task { if await model.discard() { onClose() } } }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text(WorkoutQuestion.discard.message)
        }
    }
}

#Preview {
    @Previewable @State var session: ActiveWorkoutStore?
    let store = InMemoryStore(Fixtures.sampleContents)
    Group {
        if let session {
            ActiveWorkoutScreen(session: session, exercises: store.exercises, settings: store.settings) {}
        }
    }
    .themed()
    .task {
        let new = ActiveWorkoutStore(SessionDependencies(
            workouts: store.workouts, exercises: store.exercises, programs: store.programs,
            settings: store.settings, now: { Date() }))
        try? await new.start(.routine(Fixtures.pushRoutine))
        session = new
    }
}
