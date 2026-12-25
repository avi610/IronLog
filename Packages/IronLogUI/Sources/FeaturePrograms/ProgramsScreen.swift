import DesignSystem
import SwiftUI

public struct ProgramsScreen: View {
    public init() {}

    public var body: some View {
        NavigationStack {
            ContentUnavailableView("Programs", systemImage: "calendar", description: Text("Built in step 4."))
                .navigationTitle("Programs")
        }
    }
}
