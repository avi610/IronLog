import DesignSystem
import SwiftUI

@main
struct IronLogApp: App {
    var body: some Scene {
        WindowGroup {
            DesignPreviewRoot().tint(Theme.accent)
        }
    }
}
