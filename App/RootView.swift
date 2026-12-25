import DesignSystem
import Domain
import FeatureExercises
import FeatureHistory
import FeatureRoutines
import FeatureSettings
import FeatureWorkout
import Persistence
import Session
import SwiftUI

struct RootView: View {
    let model: AppModel

    var body: some View {
        switch model.phase {
        case .loading:
            ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity).screenContent().task { await model.open() }
        case .ready(let services):
            MainTabs(services: services)
        case .failed(let message):
            EmptyState(
                "Your workouts couldn't be opened",
                message: "Nothing has been deleted. Don't remove the app, because that would delete its data.\n\n\(message)",
                systemImage: "exclamationmark.triangle", actionTitle: "Try again"
            ) { Task { await model.open() } }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .screenContent()
        }
    }
}

private struct MainTabs: View {
    let services: AppModel.Services

    @Environment(\.scenePhase) private var scenePhase
    @State private var isWorkoutOpen = false
    @State private var isSettingsOpen = false
    @State private var isStarting = false
    /// A workout the user asked for while another was in progress.
    @State private var waiting: WorkoutStart?
    @State private var errorMessage: String?

    private var store: LocalStore { services.store }
    private var session: ActiveWorkoutStore { services.session }

    var body: some View {
        TabView {
            Tab("Train", systemImage: "dumbbell") {
                TrainScreen(
                    routines: store.routines, exercises: store.exercises, programs: store.programs,
                    settings: store.settings, onStart: { start($0) }, onOpenSettings: { isSettingsOpen = true })
            }
            Tab("History", systemImage: "clock") {
                HistoryScreen(
                    workouts: store.workouts, exercises: store.exercises, routines: store.routines,
                    settings: store.settings, onRepeat: { start(.repeating($0)) })
            }
            Tab("Exercises", systemImage: "list.bullet") {
                ExerciseListScreen(exercises: store.exercises)
            }
        }
        .bottomAccessory(isShown: session.state != nil) {
            ActiveWorkoutBar(session: session) { isWorkoutOpen = true }
        }
        .fullScreenCover(isPresented: $isWorkoutOpen) {
            ActiveWorkoutScreen(session: session, exercises: store.exercises, settings: store.settings) {
                isWorkoutOpen = false
            }
            .themed()
        }
        .sheet(isPresented: $isSettingsOpen) {
            SettingsScreen(settings: store.settings, backup: store.backup).themed()
        }
        .confirmationDialog(
            "A workout is already in progress", isPresented: isPresent($waiting), titleVisibility: .visible,
            presenting: waiting
        ) { next in
            Button("Resume it") { isWorkoutOpen = true }
            Button("Discard it and start the new one", role: .destructive) { start(next, discardingCurrent: true) }
        }
        .alert("Something went wrong", isPresented: isPresent($errorMessage), presenting: errorMessage) { _ in
        } message: { Text($0) }
        .task { openAfterLoadFailure() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .background { saveBeforeSuspending() }
        }
    }

    private func isPresent<Value>(_ value: Binding<Value?>) -> Binding<Bool> {
        Binding { value.wrappedValue != nil } set: { if !$0 { value.wrappedValue = nil } }
    }

    /// Ignored while another start is running, so a double tap can't report the workout it just
    /// started as already in progress.
    private func start(_ source: WorkoutStart, discardingCurrent: Bool = false) {
        guard !isStarting else { return }
        isStarting = true
        Task {
            defer { isStarting = false }
            do {
                if discardingCurrent { try await session.discard() }
                try await session.start(source)
                isWorkoutOpen = true
            } catch SessionError.alreadyActive {
                waiting = source
            } catch SessionError.loadFailed {
                // Reports the failure to the workout screen, or finds the workout this time.
                await session.restore()
                if session.state == nil { openAfterLoadFailure() } else { waiting = source }
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }

    /// The workout screen offers to try again or discard when the saved workout can't be read.
    private func openAfterLoadFailure() {
        if case .loadFailed = session.lastError { isWorkoutOpen = true }
    }

    /// Asks iOS for time to finish saving after the app leaves the screen.
    private func saveBeforeSuspending() {
        let application = UIApplication.shared
        var task = UIBackgroundTaskIdentifier.invalid
        let end: @MainActor @Sendable () -> Void = {
            guard task != .invalid else { return }
            application.endBackgroundTask(task)
            task = .invalid
        }
        task = application.beginBackgroundTask(expirationHandler: end)
        Task {
            await session.flush()
            end()
        }
    }
}

extension View {
    @ViewBuilder
    fileprivate func bottomAccessory(isShown: Bool, @ViewBuilder content: () -> some View) -> some View {
        if #available(iOS 26.1, *) {
            tabViewBottomAccessory(isEnabled: isShown, content: content)
        } else if isShown {
            // On iOS 26.0 showing or hiding the bar rebuilds the tabs, which only costs scroll position.
            tabViewBottomAccessory(content: content)
        } else {
            self
        }
    }
}
