import Domain
import Foundation
import Observation
import Persistence
import Session
import SystemSurfaces

/// Opens storage and owns everything that lives as long as the app.
@MainActor
@Observable
final class AppModel {
    struct Services {
        let store: LocalStore
        let session: ActiveWorkoutStore
    }

    enum Phase {
        case loading
        case ready(Services)
        case failed(String)
    }

    private(set) var phase = Phase.loading
    private let restAlerts = RestNotifications()

    func open() async {
        phase = .loading
        do {
            let url = URL.applicationSupportDirectory.appending(path: "IronLog/IronLog.store")
            let store = try await LocalStore.open(at: url)
            let session = ActiveWorkoutStore(SessionDependencies(
                workouts: store.workouts, exercises: store.exercises, programs: store.programs,
                settings: store.settings, alerts: restAlerts, now: { Date() }))
            await session.restore()
            phase = .ready(Services(store: store, session: session))
        } catch {
            phase = .failed(error.localizedDescription)
        }
    }
}
