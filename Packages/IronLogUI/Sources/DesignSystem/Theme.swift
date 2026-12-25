import SwiftUI
import UIKit

public enum Theme {
    /// Rust: the one accent, for primary actions and the current value in charts.
    public static let accent = adaptive(light: 0xB93C0B, dark: 0xFF7A45)
    /// Checked sets only.
    public static let done = adaptive(light: 0x1B7F4B, dark: 0x3DD68C)
    /// Personal records only.
    public static let record = adaptive(light: 0x8A6100, dark: 0xF5C542)
    public static let background = adaptive(light: 0xF4F2F0, dark: 0x100F0E)
    public static let surface = adaptive(light: 0xFFFFFF, dark: 0x1D1B1A)
    public static let field = adaptive(light: 0xECE9E6, dark: 0x2C2927)
    /// Text and icons on top of `accent` or `done`.
    public static let onFill = adaptive(light: 0xFFFFFF, dark: 0x100F0E)

    public static let spacing: CGFloat = 16
    public static let cardRadius: CGFloat = 20
    public static let fieldRadius: CGFloat = 10

    private static func adaptive(light: UInt32, dark: UInt32) -> Color {
        Color(uiColor: UIColor { $0.userInterfaceStyle == .dark ? uiColor(dark) : uiColor(light) })
    }

    private static func uiColor(_ hex: UInt32) -> UIColor {
        UIColor(
            red: CGFloat(hex >> 16 & 0xFF) / 255, green: CGFloat(hex >> 8 & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
    }
}

extension Font {
    /// Rounded digits of equal width, so numbers don't shift as they change.
    public static func number(_ style: Font.TextStyle, weight: Font.Weight = .semibold) -> Font {
        .system(style, design: .rounded, weight: weight).monospacedDigit()
    }
}

extension View {
    public func card() -> some View {
        padding(Theme.spacing)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.surface, in: .rect(cornerRadius: Theme.cardRadius))
    }
}
