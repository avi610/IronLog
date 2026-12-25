import Charts
import DesignSystem
import Domain
import SwiftUI

public struct ExerciseProgressScreen: View {
    private struct Point: Identifiable {
        let id: UUID
        let date: Date
        let best: Weight
        let topSet: SetEntry
    }

    private let name: String
    private let points: [Point]
    private let unit: WeightUnit
    @State private var selectedDate: Date?

    public init(name: String, sessions: [ExerciseSession], unit: WeightUnit) {
        self.name = name
        self.unit = unit
        points = sessions.compactMap { session in
            Statistics.eligibleSets(in: session.performed.sets)
                .compactMap { set -> Point? in
                    guard let weight = set.weight, let reps = set.reps,
                          let best = Statistics.estimatedOneRepMax(weight: weight, reps: reps) else { return nil }
                    return Point(id: session.id, date: session.startedAt, best: best, topSet: set)
                }
                .max { $0.best < $1.best }
        }
        .sorted { $0.date < $1.date }
    }

    private var shown: Point? {
        guard let selectedDate else { return points.last }
        return points.min { abs($0.date.timeIntervalSince(selectedDate)) < abs($1.date.timeIntervalSince(selectedDate)) }
    }

    public var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    if let shown { chartCard(shown) }
                    sessionsList
                }
                .padding(Theme.spacing)
            }
            .screenContent()
            .navigationTitle(name)
        }
    }

    private func chartCard(_ shown: Point) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Estimated one-rep max").font(.subheadline).foregroundStyle(Theme.textSecondary)
                Text(shown.best.rounded(toNearest: 0.5, in: unit).label(in: unit)).font(.number(.largeTitle, weight: .bold))
                Text(shown.date, format: .dateTime.day().month(.wide)).font(.subheadline).foregroundStyle(Theme.textSecondary)
            }
            Chart {
                ForEach(points) { point in
                    LineMark(x: .value("Date", point.date), y: .value("One-rep max", point.best.value(in: unit)))
                        .lineStyle(StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
                        .foregroundStyle(Theme.accent)
                }
                PointMark(x: .value("Date", shown.date), y: .value("One-rep max", shown.best.value(in: unit)))
                    .symbolSize(90)
                    .foregroundStyle(Theme.accent)
                if selectedDate != nil {
                    RuleMark(x: .value("Date", shown.date)).foregroundStyle(Theme.textSecondary)
                }
            }
            .chartYScale(domain: .automatic(includesZero: false))
            .chartXAxis { AxisMarks(values: .stride(by: .month)) { AxisValueLabel(format: .dateTime.month(.abbreviated)).foregroundStyle(Theme.textSecondary) } }
            .chartYAxis {
                AxisMarks(values: .automatic(desiredCount: 4)) {
                    AxisGridLine().foregroundStyle(Theme.line.opacity(0.6))
                    AxisValueLabel().foregroundStyle(Theme.textSecondary)
                }
            }
            .chartXSelection(value: $selectedDate)
            .frame(height: 200)
        }
        .card()
    }

    private var sessionsList: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Best set each session").font(.title3.bold())
            VStack(spacing: 14) {
                ForEach(points.reversed()) { point in
                    HStack {
                        Text(point.date, format: .dateTime.day().month(.abbreviated)).foregroundStyle(Theme.textSecondary)
                        Spacer()
                        Text("\(point.topSet.weight?.label(in: unit) ?? "") × \(point.topSet.reps ?? 0)").font(.number(.body))
                    }
                }
            }
            .card()
        }
    }
}
