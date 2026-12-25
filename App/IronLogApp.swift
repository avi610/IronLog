import DesignSystem
import SwiftUI

@main
struct IronLogApp: App {
    @State private var model = AppModel()

    init() { ThemeSetup.apply() }

    var body: some Scene {
        WindowGroup {
            RootView(model: model).themed()
        }
    }
}
