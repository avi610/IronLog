import Domain
import SwiftUI

/// A circular countdown worked out from the timer's dates, so it is right after the app was in the background.
/// With Reduce Motion the ring moves once a second instead of sweeping.
public struct RestRing: View {
    private let rest: RestTimer
    private let maxDiameter: CGFloat
    @ScaledMetric private var diameter: CGFloat
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// `diameter` is the size at the default text size. It grows with Dynamic Type up to twice that.
    public init(rest: RestTimer, diameter: CGFloat = 120) {
        self.rest = rest
        maxDiameter = diameter * 2
        _diameter = ScaledMetric(wrappedValue: diameter)
    }

    public var body: some View {
        TimelineView(RestSchedule(end: rest.endsAt, updatesPerSecond: reduceMotion ? 1 : 15)) { context in
            ring(remaining: rest.remaining(at: context.date))
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Rest")
        .accessibilityAddTraits(.updatesFrequently)
    }

    private func ring(remaining: TimeInterval) -> some View {
        let size = min(diameter, maxDiameter)
        let lineWidth = max(4, size * 0.07)
        // Small tolerance, so an update due exactly on the second never shows the second before.
        let seconds = Int((remaining - 0.01).rounded(.up))
        let shown = reduceMotion ? Double(seconds) : remaining
        let total = rest.endsAt.timeIntervalSince(rest.startedAt)
        let fraction = total > 0 ? min(1, max(0, shown / total)) : 0
        return ZStack {
            Circle().stroke(Theme.field, lineWidth: lineWidth)
            Circle()
                .trim(from: 0, to: fraction)
                .stroke(Theme.accent, style: StrokeStyle(lineWidth: lineWidth, lineCap: fraction > 0 ? .round : .butt))
                .rotationEffect(.degrees(-90))
            Text("\(seconds / 60):\(seconds % 60 < 10 ? "0" : "")\(seconds % 60)")
                .font(.system(size: size * 0.27, weight: .bold, design: .rounded).monospacedDigit())
                .foregroundStyle(Theme.text)
                .lineLimit(1)
                .minimumScaleFactor(0.5)
                .padding(.horizontal, lineWidth * 2)
        }
        .padding(lineWidth / 2)
        .frame(width: size, height: size)
        .accessibilityValue(
            seconds == 0
                ? "Over"
                : Duration.seconds(seconds).formatted(.units(allowed: [.minutes, .seconds], width: .wide)) + " left")
    }
}

/// Ticks in step with the end time and stops there, so a finished timer costs nothing.
private struct RestSchedule: TimelineSchedule {
    let end: Date
    let updatesPerSecond: Double

    func entries(from start: Date, mode: Mode) -> some Sequence<Date> {
        let rate = mode == .lowFrequency ? 1 : updatesPerSecond
        let ticks = max(0, (end.timeIntervalSince(start) * rate).rounded(.up))
        return sequence(state: (first: true, left: ticks)) { state -> Date? in
            if state.first {
                state.first = false
                return start
            }
            guard state.left > 0 else { return nil }
            state.left -= 1
            return end.addingTimeInterval(-state.left / rate)
        }
    }
}

#Preview {
    let now = Date()
    VStack(spacing: 24) {
        RestRing(rest: RestTimer(setID: UUID(), startedAt: now.addingTimeInterval(-46), endsAt: now.addingTimeInterval(134)))
        RestRing(rest: RestTimer(setID: UUID(), startedAt: now, endsAt: now.addingTimeInterval(5)), diameter: 56)
        RestRing(rest: RestTimer(setID: UUID(), startedAt: now.addingTimeInterval(-60), endsAt: now))
    }
    .padding()
    .screenContent()
    .themed()
}
