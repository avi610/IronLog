import Domain
import Foundation
import Observation

@MainActor
@Observable
final class ExercisePickerModel {
    let browser: ExerciseBrowser
    let selection: ExercisePickerView.Selection
    /// In the order they were tapped.
    private(set) var chosenIDs: [UUID] = []

    @ObservationIgnored private let onPick: ([UUID]) -> Void
    private(set) var isFinished = false

    init(
        exercises: any ExerciseRepository, selection: ExercisePickerView.Selection, onPick: @escaping ([UUID]) -> Void
    ) {
        browser = ExerciseBrowser(repository: exercises)
        self.selection = selection
        self.onPick = onPick
    }

    var chosen: [Exercise] { chosenIDs.compactMap(browser.exercise) }

    func isChosen(_ id: UUID) -> Bool { chosenIDs.contains(id) }

    /// Picks at once in single mode; otherwise adds the exercise or takes it out again.
    func tap(_ id: UUID) {
        guard !isFinished else { return }
        switch selection {
        case .single:
            chosenIDs = [id]
            confirm()
        case .multiple:
            if isChosen(id) { remove(id) } else { chosenIDs.append(id) }
        }
    }

    func remove(_ id: UUID) { chosenIDs.removeAll { $0 == id } }

    /// Selects a new exercise and clears the search that led to it.
    func created(_ exercise: Exercise) {
        browser.insert(exercise)
        browser.query = ""
        browser.clearFilters()
        if !isChosen(exercise.id) { tap(exercise.id) }
    }

    func confirm() {
        // An exercise deleted since it was tapped is left out.
        let ids = chosen.map(\.id)
        guard !isFinished, !ids.isEmpty else { return }
        isFinished = true
        onPick(ids)
    }
}
