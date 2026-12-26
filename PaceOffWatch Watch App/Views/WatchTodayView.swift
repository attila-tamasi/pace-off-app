// WatchTodayView.swift
// The watch's first screen: today's run as one number, its pace and the
// readiness verdict, with Start always in reach. Scrolling shows why today
// is what it is, and the run's steps.

import SwiftUI

struct WatchTodayView: View {

    /// Today's day, nil until the iPhone has sent one.
    let day: WatchDay?
    let lastRun: RunRecord?
    let isStarting: Bool
    let problem: WorkoutSessionManager.Problem?
    let onStart: () -> Void

    private var units: UnitFormatter { UnitFormatter(unit: day?.unit ?? UnitFormatter.runner.unit) }
    private var isDone: Bool { day?.isDone(lastWatchRun: lastRun) ?? false }
    /// Start leads only when there's a run to do. On a rest day, or once
    /// today's run is in, it's still there, at the end of the page.
    private var startLeads: Bool { day.map { $0.isRunDay && !isDone } ?? true }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                if let problem { ProblemNote(problem: problem) }
                if let day {
                    headline(day)
                    details(day)
                } else {
                    missingDay
                }
                if !startLeads {
                    startButton("Run Anyway").buttonStyle(.bordered)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .scenePadding(.horizontal)
        }
        .navigationTitle("Today")
        .safeAreaInset(edge: .bottom) {
            if startLeads {
                startButton("Start Run")
                    .buttonStyle(.glassProminent)
                    .scenePadding(.horizontal)
            }
        }
    }

    // MARK: - The day

    private func headline(_ day: WatchDay) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            if let goal = day.goal(in: units) {
                Text(day.title)
                    .font(.headline)
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text(goal.number)
                        .scaledFont(size: 48, weight: .bold, design: .rounded)
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                    Text(goal.unit)
                        .font(.title3)
                        .foregroundStyle(.secondary)
                }
                if let pace = day.paceText(in: units) {
                    Text(pace)
                        .foregroundStyle(.secondary)
                }
            } else {
                Text(day.title)
                    .scaledFont(size: 40, weight: .bold, design: .rounded)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                if let strength = day.strengthSummary, day.kind == .strength {
                    Text(strength)
                        .foregroundStyle(.secondary)
                }
            }
            if isDone {
                Label("Done", systemImage: "checkmark.circle.fill")
                    .foregroundStyle(.green)
            } else if let level = day.readinessLevel {
                ReadinessLabel(level: level)
            }
        }
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private func details(_ day: WatchDay) -> some View {
        ForEach(day.notes, id: \.self) { note in
            Text(note)
                .font(.footnote)
        }
        if let blocks = day.blocks, blocks.flattened.count > 1 {
            StepList(blocks: blocks, units: units)
        }
        if day.isRunDay, let strength = day.strengthSummary {
            Label(strength, systemImage: "dumbbell.fill")
                .font(.footnote)
        }
        if let sentence = day.readinessSentence ?? day.voiceLine {
            Text(sentence)
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
    }

    private var missingDay: some View {
        VStack(alignment: .leading, spacing: 6) {
            Label("No run for today yet", systemImage: "iphone")
                .font(.headline)
            Text("Open Pace Off on your iPhone to get today's run. You can still run without a goal.")
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
    }

    private func startButton(_ title: LocalizedStringKey) -> some View {
        Button(action: onStart) {
            Label(isStarting ? "Starting…" : title, systemImage: "figure.run")
                .frame(maxWidth: .infinity)
        }
        .disabled(isStarting)
    }
}

// MARK: - Parts

/// The verdict as a symbol and a word, never colour alone. The same words
/// and symbols as on the iPhone.
struct ReadinessLabel: View {
    let level: ReadinessLevel

    var body: some View {
        switch level {
        case .green:
            Label("Ready", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
        case .yellow:
            Label("Ease off", systemImage: "exclamationmark.circle.fill").foregroundStyle(.yellow)
        case .red:
            Label("Rest", systemImage: "moon.zzz.fill").foregroundStyle(.red)
        }
    }
}

private struct ProblemNote: View {
    let problem: WorkoutSessionManager.Problem

    var body: some View {
        Label {
            switch problem {
            case .healthAccess:
                Text("Pace Off can't save runs. Allow Workouts in Settings › Health › Apps on this watch, then start again.")
            case .couldNotStart:
                Text("The run didn't start. End any other workout, then try again.")
            }
        } icon: {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(.yellow)
        }
        .font(.footnote)
    }
}

/// The run's steps, repeats folded: "4 × 1 km".
private struct StepList: View {
    let blocks: WorkoutBlocks
    let units: UnitFormatter

    private struct Row: Identifiable {
        let id: Int
        let purpose: WorkoutStep.Purpose
        let label: LocalizedStringKey
        let detail: String
    }

    /// Work steps are counted together, as the plan writes them: the reps
    /// with a jog between are two blocks, the last rep has none after it.
    private var rows: [Row] {
        var rows: [Row] = []
        for step in blocks.flattened {
            if rows.contains(where: { $0.purpose == step.purpose }) { continue }
            let count = blocks.flattened.filter { $0.purpose == step.purpose }.count
            let length = step.durationSeconds.map { RunWalkSession.text(seconds: Int($0)) } ?? units.distance(step.distanceMeters)
            rows.append(Row(id: rows.count, purpose: step.purpose, label: step.label,
                            detail: count > 1 ? "\(count) × \(length)" : length))
        }
        return rows
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            ForEach(rows) { row in
                ViewThatFits(in: .horizontal) {
                    HStack {
                        Text(row.label)
                        Spacer()
                        Text(row.detail).foregroundStyle(.secondary)
                    }
                    VStack(alignment: .leading) {
                        Text(row.label)
                        Text(row.detail).foregroundStyle(.secondary)
                    }
                }
                .accessibilityElement(children: .combine)
            }
        }
        .font(.footnote)
    }
}

extension WorkoutStep {
    var label: LocalizedStringKey {
        guard isWalk == true else { return purpose.label }
        switch purpose {
        case .warmUp: return "Warm-up walk"
        case .coolDown: return "Cool-down walk"
        case .work, .recovery: return "Walk"
        }
    }
}

extension WorkoutStep.Purpose {
    var label: LocalizedStringKey {
        switch self {
        case .warmUp: return "Warm-up"
        case .work: return "Run"
        case .recovery: return "Easy jog"
        case .coolDown: return "Cool-down"
        }
    }
}

#if DEBUG
#Preview("Threshold day") {
    SampleScreen(name: .today)
}

#Preview("Rest day") {
    SampleScreen(name: .rest)
}

#Preview("Nothing sent yet") {
    SampleScreen(name: .missing)
}
#endif
