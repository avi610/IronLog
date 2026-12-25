import SwiftUI
import UIKit

/// Colours from the Kanagawa "wave" theme (github.com/rebelot/kanagawa.nvim), named as they are there.
/// Wave is dark only, so the app always runs in dark mode.
public enum Theme {
    /// crystalBlue: the one accent, for actions and chart lines.
    public static let accent = Color(hex: 0x7E9CD8)
    /// springBlue: `accent` while pressed.
    public static let accentPressed = Color(hex: 0x7FB4CA)
    /// springGreen: checked sets only.
    public static let done = Color(hex: 0x98BB6C)
    /// carpYellow: personal records only.
    public static let record = Color(hex: 0xE6C384)
    /// waveRed: delete and discard.
    public static let destructive = Color(hex: 0xE46876)
    /// peachRed: `destructive` while pressed.
    public static let destructivePressed = Color(hex: 0xFF5D62)
    /// sumiInk3
    public static let background = Color(hex: 0x1F1F28)
    /// sumiInk4
    public static let surface = Color(hex: 0x2A2A37)
    /// sumiInk5
    public static let field = Color(hex: 0x363646)
    /// sumiInk6: borders and gridlines, never text.
    public static let line = Color(hex: 0x54546D)
    /// fujiWhite
    public static let text = Color(hex: 0xDCD7BA)
    /// oniViolet2
    public static let textSecondary = Color(hex: 0xB8B4D0)
    /// sumiInk0: text and icons on top of `accent` or `done`.
    public static let onFill = Color(hex: 0x16161D)

    public static let spacing: CGFloat = 16
    public static let cardRadius: CGFloat = 20
    public static let fieldRadius: CGFloat = 10
}

extension Color {
    fileprivate init(hex: UInt32) {
        self.init(
            red: Double(hex >> 16 & 0xFF) / 255, green: Double(hex >> 8 & 0xFF) / 255, blue: Double(hex & 0xFF) / 255)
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

extension View {
    /// Applies the theme to a whole screen tree. Use once at the root and once inside each full-screen cover or sheet.
    public func themed() -> some View {
        tint(Theme.accent).preferredColorScheme(.dark)
    }

    /// Text colours and background for a screen's content. Text colour is set here rather than at the
    /// root because it would also override the accent on toolbar buttons and tab icons.
    public func screenContent() -> some View {
        foregroundStyle(Theme.text, Theme.textSecondary).background(Theme.background)
    }

    /// Marks a plain or bordered button inside `screenContent` as an action.
    public func actionColor() -> some View { foregroundStyle(Theme.accent) }
}

@MainActor
public enum ThemeSetup {
    /// Navigation titles ignore SwiftUI text colours, so UIKit sets them. Call once at launch.
    public static func apply() {
        let title: [NSAttributedString.Key: Any] = [.foregroundColor: UIColor(Theme.text)]
        UINavigationBar.appearance().largeTitleTextAttributes = title
        UINavigationBar.appearance().titleTextAttributes = title
    }
}
