import DesignSystem
import Domain
import Session
import SwiftUI

/// The minimised workout, shown above the tab bar.
public struct ActiveWorkoutBar: View {
    private let session: ActiveWorkoutStore
    private let onOpen: () -> Void
    @Environment(\.tabViewBottomAccessoryPlacement) private var placement

    public init(session: ActiveWorkoutStore, onOpen: @escaping () -> Void) {
        self.session = session
        self.onOpen = onOpen
    }

    public var body: some View {
        if let state = session.state {
            Button(action: onOpen) {
                HStack(spacing: 8) {
                    Text(state.workout.name).font(.subheadline.weight(.semibold)).lineLimit(1)
                    Spacer(minLength: 0)
                    time(state).layoutPriority(1)
                    // The inline bar shares its row with the tabs, so it has no room to spare.
                    if placement != .inline {
                        Image(systemName: "chevron.up").foregroundStyle(Theme.textSecondary).accessibilityHidden(true)
                    }
                }
                .padding(.horizontal)
                .frame(maxHeight: .infinity)
                .foregroundStyle(Theme.text)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            // The system fixes the bar's height.
            .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
            .accessibilityElement(children: .combine)
            .accessibilityHint("Opens the workout in progress")
        }
    }

    private func time(_ state: ActiveWorkoutState) -> some View {
        WhileResting(rest: state.rest) { seconds in
            Label(Clock.text(seconds), systemImage: "timer")
                .labelIconToTitleSpacing(4)
                .foregroundStyle(Theme.accent)
                .accessibilityLabel("Rest")
                .accessibilityValue("\(Clock.spoken(seconds)) left")
        } otherwise: {
            ElapsedTime(startedAt: state.workout.startedAt)
        }
        .font(.number(.subheadline))
        .lineLimit(1)
        .fixedSize()
    }
}
