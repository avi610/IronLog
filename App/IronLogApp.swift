import DesignSystem
import SwiftUI

@main
struct IronLogApp: App {
    init() { ThemeSetup.apply() }

    var body: some Scene {
        WindowGroup {
            DesignPreviewRoot().themed()
        }
    }
}
