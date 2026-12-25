import DesignSystem
import Domain
import SwiftUI

/// The browser's sections as list content. Search results have no header.
package struct ExerciseSections<Row: View>: View {
    private let sections: [ExerciseBrowser.Section]
    private let row: (Exercise) -> Row

    package init(_ sections: [ExerciseBrowser.Section], @ViewBuilder row: @escaping (Exercise) -> Row) {
        self.sections = sections
        self.row = row
    }

    package var body: some View {
        ForEach(sections) { section in
            Section {
                ForEach(section.exercises, content: row)
            } header: {
                if !section.title.isEmpty { Text(section.title) }
            }
        }
        .listRowBackground(Theme.surface)
    }
}
