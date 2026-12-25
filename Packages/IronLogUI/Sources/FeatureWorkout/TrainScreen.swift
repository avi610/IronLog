import SwiftUI

public struct TrainScreen: View {
    public init() {}

    public var body: some View {
        NavigationStack {
            ContentUnavailableView(
                "No workouts yet",
                systemImage: "dumbbell",
                description: Text("We'll build this screen in Milestone 2.")
            )
            .navigationTitle("Train")
        }
    }
}

#Preview {
    TrainScreen()
}
