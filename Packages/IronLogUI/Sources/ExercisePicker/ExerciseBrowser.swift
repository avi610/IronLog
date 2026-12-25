import Domain
import Foundation
import Observation

/// Search, filters and grouping, shared by the picker and the exercise list.
@MainActor
@Observable
package final class ExerciseBrowser {
    package enum Grouping: Sendable, CaseIterable { case muscle, alphabetical }

    package struct Section: Identifiable, Equatable {
        /// Empty for search results, which are ordered by how well they match.
        package let title: String
        package let exercises: [Exercise]
        package var id: String { title }
    }

    package enum Content: Equatable {
        case loading
        /// There is nothing to browse, before any search or filter.
        case empty
        case noMatches
        case sections([Section])
    }

    package var query = "" { didSet { if query != oldValue { refresh() } } }
    package var muscle: Muscle? { didSet { if muscle != oldValue { refresh() } } }
    package var equipment: Equipment? { didSet { if equipment != oldValue { refresh() } } }
    package var grouping: Grouping { didSet { if grouping != oldValue { refresh() } } }
    package var showsArchived = false { didSet { if showsArchived != oldValue { refresh() } } }

    package private(set) var content = Content.loading
    /// Archived exercises that match but are hidden.
    package private(set) var hiddenArchivedCount = 0
    /// Nothing is shown, but the search alone would find something.
    package private(set) var filtersHideMatches = false
    /// Every exercise by name, including archived ones.
    package private(set) var all: [Exercise] = []

    package let repository: any ExerciseRepository
    @ObservationIgnored private var entries: [SearchEntry] = []
    @ObservationIgnored private var hasLoaded = false

    package init(repository: any ExerciseRepository, grouping: Grouping = .alphabetical) {
        self.repository = repository
        self.grouping = grouping
    }

    /// Follows the catalog until the task is cancelled.
    package func observe() async {
        for await exercises in repository.observeAll() { receive(exercises) }
    }

    package func receive(_ exercises: [Exercise]) {
        guard !hasLoaded || exercises.count != all.count || Set(exercises) != Set(all) else { return }
        hasLoaded = true
        all = exercises.sorted {
            let order = $0.name.localizedStandardCompare($1.name)
            return order == .orderedSame ? $0.id.uuidString < $1.id.uuidString : order == .orderedAscending
        }
        entries = all.map(SearchEntry.init)
        refresh()
    }

    /// Shows a saved exercise at once instead of waiting for the next catalog update.
    package func insert(_ exercise: Exercise) {
        receive(all.filter { $0.id != exercise.id } + [exercise])
    }

    package func exercise(id: UUID) -> Exercise? { all.first { $0.id == id } }

    package var isSearching: Bool { !SearchQuery(query).isEmpty }
    package var hasFilters: Bool { muscle != nil || equipment != nil }

    /// The searched name, tidied for a new exercise.
    package var suggestedName: String { query.trimmingCharacters(in: .whitespacesAndNewlines) }

    package func clearFilters() {
        muscle = nil
        equipment = nil
    }

    private func refresh() {
        guard hasLoaded else { return }
        let query = SearchQuery(query)
        let matches = entries.filter {
            (muscle == nil || $0.exercise.primaryMuscle == muscle)
                && (equipment == nil || $0.exercise.equipment == equipment)
        }
        // Sorting is stable, so equal ranks keep the order by name.
        let ranked = query.isEmpty
            ? matches.map(\.exercise)
            : matches.compactMap { entry in entry.rank(for: query).map { (entry.exercise, $0) } }
                .sorted { $0.1 < $1.1 }.map(\.0)
        let visible = showsArchived ? ranked : ranked.filter { !$0.isArchived }
        hiddenArchivedCount = ranked.count - visible.count

        filtersHideMatches = visible.isEmpty && hasFilters && !query.isEmpty
            && entries.contains { (showsArchived || !$0.exercise.isArchived) && $0.rank(for: query) != nil }

        if visible.isEmpty {
            content = query.isEmpty && !hasFilters ? .empty : .noMatches
        } else if !query.isEmpty {
            content = .sections([Section(title: "", exercises: visible)])
        } else {
            content = .sections(grouped(visible))
        }
    }

    private func grouped(_ exercises: [Exercise]) -> [Section] {
        switch grouping {
        case .muscle:
            let groups = Dictionary(grouping: exercises, by: \.primaryMuscle)
            return Muscle.allCases.compactMap { muscle in
                groups[muscle].map { Section(title: muscle.displayName, exercises: $0) }
            }
        case .alphabetical:
            let groups = Dictionary(grouping: exercises) { exercise -> String in
                guard let first = SearchText(exercise.name).joined.first, first.isLetter else { return "#" }
                return first.uppercased()
            }
            return groups.sorted { $0.key.localizedStandardCompare($1.key) == .orderedAscending }
                .map { Section(title: $0.key, exercises: $0.value) }
        }
    }
}
