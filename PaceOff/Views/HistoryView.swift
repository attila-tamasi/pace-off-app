// HistoryView.swift
// Chronological list of all running workouts from HealthKit.

import SwiftUI

struct HistoryView: View {

    @Environment(\.openURL) private var openURL
    @State private var runs: [RunRecord] = []
    @State private var isLoading = false
    /// How each run went against its day, where the ledger knows the day.
    @State private var verdicts: [UUID: RunVerdict] = [:]

    var body: some View {
        List {
            if isLoading && runs.isEmpty {
                ProgressView().frame(maxWidth: .infinity, alignment: .center)
            } else if runs.isEmpty {
                ContentUnavailableView {
                    Label("No runs yet", systemImage: "figure.run")
                } description: {
                    Text("Once you log a run, it'll appear here from Apple Health. If you already have, check that Runlark may read your workouts there.")
                } actions: {
                    Button("Open Health") {
                        if let url = URL(string: "x-apple-health://") { openURL(url) }
                    }
                    .buttonStyle(.borderedProminent)
                }
            } else {
                ForEach(grouped(), id: \.month) { group in
                    Section(header: Text(group.month)) {
                        ForEach(group.runs) { run in
                            NavigationLink(destination: RunDetailView(run: run)) {
                                RunRow(run: run, verdict: verdicts[run.id])
                            }
                        }
                    }
                }
            }
        }
        .navigationTitle("History")
        .task { await load() }
        .refreshable { await load() }
    }

    private func load() async {
        isLoading = true
        defer { isLoading = false }
        // Render cached runs first so the list isn't blank while HealthKit churns.
        if let cached = await HealthDataCache.shared.load(), !cached.runs.isEmpty {
            self.runs = cached.runs.sorted { $0.startDate > $1.startDate }
            await loadVerdicts()
        }
        let fetched = await HealthKitService.shared.fetchRuns(daysBack: 365)
        // An empty read over cached runs is more likely a locked or failed
        // read than data gone: keep what's on screen.
        guard !fetched.isEmpty || runs.isEmpty else { return }
        self.runs = fetched.sorted { $0.startDate > $1.startDate }
        await loadVerdicts()
    }

    private func loadVerdicts() async {
        verdicts = RunReviewFacts.verdicts(for: runs, ledger: await RunLedger.shared.load())
    }

    private func grouped() -> [(month: String, runs: [RunRecord])] {
        let formatter = DateFormatter()
        formatter.setLocalizedDateFormatFromTemplate("MMMMyyyy")
        let grouped = Dictionary(grouping: runs) { formatter.string(from: $0.startDate) }
        return grouped
            .sorted { ($0.value.first?.startDate ?? .distantPast) > ($1.value.first?.startDate ?? .distantPast) }
            .map { (month: $0.key, runs: $0.value) }
    }
}

private struct RunRow: View {
    let run: RunRecord
    var verdict: RunVerdict?
    @Environment(\.dynamicTypeSize) private var textSize

    var body: some View {
        HStack(spacing: 14) {
            // Decoration: at the largest text sizes the words need the room.
            if !textSize.isAccessibilitySize {
                Image(systemName: "figure.run")
                    .font(.title3)
                    .foregroundStyle(BrandPalette.trackText)
                    .frame(width: 36, height: 36)
                    .background(BrandPalette.track.opacity(0.14), in: Circle())
            }

            VStack(alignment: .leading, spacing: 4) {
                Text(run.startDate.formatted(.dateTime.weekday(.abbreviated).month().day()))
                    .font(.system(.body, design: .rounded, weight: .semibold))
                Text("\(UnitFormatter.runner.distanceTwoDecimals(run.distanceMeters)) · \(run.formattedPace(in: .runner)) · \(run.formattedDuration)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                if let verdict {
                    Text(verdict.label)
                        .font(.system(.caption, design: .rounded, weight: .semibold))
                        .foregroundStyle(verdict.color)
                }
            }

            Spacer()

            if let hit = verdict?.isHit {
                Image(systemName: hit ? "checkmark.circle.fill" : "circle.bottomhalf.filled")
                    .foregroundStyle(hit ? BrandPalette.goodText : BrandPalette.cautionText)
                    .accessibilityLabel(hit ? Text("Day's run done") : Text("Day's run not finished"))
            }
        }
        .accessibilityElement(children: .combine)
        .padding(.vertical, 4)
    }
}

#if DEBUG
#Preview("History (empty)") {
    NavigationStack { HistoryView() }
}

#Preview("Run row") {
    List {
        RunRow(run: .sample, verdict: .onPlan)
        RunRow(run: .sample, verdict: .easyTooHard)
        RunRow(run: .sample, verdict: .cutShort)
        RunRow(run: .sample, verdict: .unplanned)
        RunRow(run: .sample)
    }
}
#endif
