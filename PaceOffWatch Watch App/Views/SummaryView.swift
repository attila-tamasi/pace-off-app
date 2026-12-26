// SummaryView.swift
// How the run went, the moment it's saved: against today's goal first, then
// the figures.

import SwiftUI

struct SummaryView: View {

    let run: RunRecord
    /// The day the run belongs to, nil when the phone hadn't sent one.
    let day: WatchDay?
    let isSaved: Bool
    let onDone: () -> Void

    private var units: UnitFormatter { .runner }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                verdict
                Text("\(units.numberTwoDecimals(run.distanceMeters)) \(units.unit.symbol)")
                    .scaledFont(size: 36, weight: .bold, design: .rounded)
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                FigureRow(label: "Time", value: run.formattedDuration)
                FigureRow(label: "Average pace", value: run.formattedPace(in: units))
                if let heartRate = run.averageHeartRate {
                    FigureRow(label: "Average heart rate", value: "\(Int(heartRate.rounded())) bpm")
                }
                if let energy = run.activeEnergyKcal {
                    FigureRow(label: "Active energy", value: "\(Int(energy.rounded())) kcal")
                }
                saved
                Button(action: onDone) {
                    Text("Done").frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .scenePadding(.horizontal)
        }
        .navigationTitle("Summary")
    }

    @ViewBuilder
    private var verdict: some View {
        if let day, let goal = day.distanceMeters {
            if day.isMet(byRunMeters: run.distanceMeters) {
                Label("Today's run is done", systemImage: "checkmark.circle.fill")
                    .font(.headline)
                    .foregroundStyle(.green)
            } else {
                Label("Short of today's \(units.distance(goal))", systemImage: "flag")
                    .font(.headline)
            }
        }
    }

    private var saved: some View {
        Group {
            if isSaved {
                Label("Saved to Apple Health", systemImage: "heart.text.square")
                    .foregroundStyle(.secondary)
            } else {
                Label("Apple Health didn't take this run, so it isn't saved.",
                      systemImage: "exclamationmark.triangle.fill")
            }
        }
        .font(.footnote)
    }
}

#if DEBUG
#Preview("Done") {
    SampleScreen(name: .summary)
}
#endif
