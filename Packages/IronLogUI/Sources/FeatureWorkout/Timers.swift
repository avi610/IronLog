import DesignSystem
import Domain
import SwiftUI

/// Counts up from the start of the workout.
struct ElapsedTime: View {
    let startedAt: Date

    var body: some View {
        TimelineView(.periodic(from: startedAt, by: 1)) { context in
            let seconds = Int(context.date.timeIntervalSince(startedAt).rounded())
            Text(Clock.text(seconds))
                .accessibilityLabel("Elapsed time")
                .accessibilityValue(Clock.spoken(seconds))
                .accessibilityAddTraits(.updatesFrequently)
        }
    }
}

/// Shows `resting` with the seconds left, then switches to `otherwise` by itself when rest ends.
/// The session keeps a rest that has run out, so its presence alone does not mean resting.
struct WhileResting<Resting: View, Otherwise: View>: View {
    let rest: RestTimer?
    @ViewBuilder let resting: (Int) -> Resting
    @ViewBuilder let otherwise: () -> Otherwise

    var body: some View {
        if let rest {
            TimelineView(.periodic(from: rest.startedAt, by: 1)) { context in
                let seconds = Clock.secondsLeft(of: rest, at: context.date)
                if seconds > 0 { resting(seconds) } else { otherwise() }
            }
        } else {
            otherwise()
        }
    }
}

struct RestBar: View {
    let secondsLeft: Int
    let onExtend: () -> Void
    let onSkip: () -> Void

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 12) {
                countdown
                Spacer(minLength: 0)
                buttons
            }
            VStack(alignment: .leading, spacing: 8) {
                countdown
                buttons
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity)
        .background(Theme.surface, in: .rect(cornerRadius: 26))
        .overlay { RoundedRectangle(cornerRadius: 26).strokeBorder(Theme.line) }
        .shadow(color: .black.opacity(0.18), radius: 16, y: 6)
        .padding(.horizontal, Theme.spacing)
        .padding(.bottom, 8)
        // Larger would leave too little room for the sets above.
        .dynamicTypeSize(...DynamicTypeSize.accessibility2)
    }

    private var countdown: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Rest").font(.caption).foregroundStyle(Theme.textSecondary)
            Text(Clock.text(secondsLeft)).font(.number(.title, weight: .bold)).foregroundStyle(Theme.text)
        }
        .fixedSize()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Rest")
        .accessibilityValue("\(Clock.spoken(secondsLeft)) left")
        .accessibilityAddTraits(.updatesFrequently)
    }

    private var buttons: some View {
        HStack(spacing: 8) {
            Button("+15 s", action: onExtend).accessibilityLabel("Add 15 seconds")
            Button("Skip", action: onSkip).accessibilityLabel("Skip rest")
        }
        .lineLimit(1)
        .buttonStyle(.secondary)
    }
}

#Preview {
    VStack {
        RestBar(secondsLeft: 95, onExtend: {}, onSkip: {})
        RestBar(secondsLeft: 5, onExtend: {}, onSkip: {}).dynamicTypeSize(.accessibility5)
    }
    .screenContent()
    .themed()
}
