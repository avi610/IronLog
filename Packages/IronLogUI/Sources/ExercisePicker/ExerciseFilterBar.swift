import DesignSystem
import Domain
import SwiftUI

/// Muscle and equipment menus, for a `safeAreaBar` above the list. Scrolls sideways when they don't fit.
package struct ExerciseFilterBar: View {
    @Bindable private var browser: ExerciseBrowser

    package init(browser: ExerciseBrowser) { self.browser = browser }

    package var body: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 8) {
                menu("Muscle", selection: $browser.muscle, name: \.displayName)
                menu("Equipment", selection: $browser.equipment, name: \.displayName)
                if browser.hasFilters {
                    Button("Clear") { browser.clearFilters() }
                        .buttonStyle(.secondary)
                        .barTextSize()
                        .accessibilityLabel("Clear filters")
                }
            }
            .padding(.horizontal, Theme.spacing)
            .padding(.vertical, 8)
        }
        .scrollIndicators(.hidden)
        .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
    }

    private func menu<Value: Hashable & CaseIterable>(
        _ title: String, selection: Binding<Value?>, name: @escaping (Value) -> String
    ) -> some View {
        Menu {
            Picker(title, selection: selection) {
                Text("Any").tag(Value?.none)
                ForEach(Array(Value.allCases), id: \.self) { Text(name($0)).tag(Value?.some($0)) }
            }
        } label: {
            let isOn = selection.wrappedValue != nil
            HStack(spacing: 6) {
                Text(selection.wrappedValue.map(name) ?? title)
                Image(systemName: "chevron.down").font(.caption.weight(.semibold)).accessibilityHidden(true)
            }
            .font(.body.weight(.semibold))
            .foregroundStyle(isOn ? Theme.onFill : Theme.accent)
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .frame(minHeight: 44)
            .background(isOn ? Theme.accent : Theme.background, in: .rect(cornerRadius: 22))
            .overlay { RoundedRectangle(cornerRadius: 22).strokeBorder(Theme.accent) }
            .contentShape(.rect(cornerRadius: 22))
        }
        .barTextSize()
        .accessibilityLabel("\(title) filter")
        .accessibilityValue(selection.wrappedValue.map(name) ?? "Any")
    }
}

extension View {
    /// Limits text size in a bar that stays on screen, as system bars do, so that it doesn't crowd out
    /// the list above the keyboard. Holding a control shows its label enlarged.
    func barTextSize() -> some View {
        dynamicTypeSize(...DynamicTypeSize.xxxLarge).accessibilityShowsLargeContentViewer()
    }
}
