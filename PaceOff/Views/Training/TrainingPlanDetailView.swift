// TrainingPlanDetailView.swift
// Week-by-week view of a TrainingPlan. From the picker it's a preview: the
// "Select this plan" button, always in reach at the bottom, commits the
// plan to TrainingPlanStore and pops back. From the Plan tab it shows the active
// plan, without the button.

import SwiftUI

struct TrainingPlanDetailView: View {

    let plan: TrainingPlan

    /// The runner's unit (kilometres or miles).
    private var units: UnitFormatter { .runner }
    /// False when showing the plan that's already active.
    var showsSelectButton = true

    @Environment(TrainingPlanStore.self) private var planStore
    @Environment(TodayViewModel.self) private var todayVM: TodayViewModel?
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize

    @State private var confirming = false

    var body: some View {
        ScrollView {
            VStack(spacing: 20) {
                header
                if let runWalk = plan.runWalk {
                    // From the first week the runner has been on: a plan
                    // that starts later leaves the easier ones out.
                    ForEach(plan.weeks.dropFirst(runWalk.stages.map(\.week).min() ?? 0)) { week in
                        runWalkWeekCard(week)
                    }
                } else {
                    ForEach(plan.weeks) { week in
                        weekCard(week)
                    }
                }
            }
            .padding(20)
        }
        .safeAreaInset(edge: .bottom) {
            if showsSelectButton {
                selectButton
                    .padding(.horizontal, 20)
                    .padding(.vertical, 12)
                    .readableColumn(maxWidth: 480)
            }
        }
        .background(Color(.systemGroupedBackground))
        .navigationTitle(plan.displayName)
        .navigationBarTitleDisplayMode(.inline)
        .alert("Activate this plan?", isPresented: $confirming) {
            Button("Activate", role: .none) { activate() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This replaces the plan you have running.")
        }
    }

    // MARK: - Header

    /// Where the paces come from ("Paces from your 10 km on 3 Nov
    /// (48:12)"), with the Pace Score. A plan saved before its source was kept
    /// says only the Pace Score.
    private var paceSourceText: String {
        let vdot = Int(plan.vdot.rounded())
        if let source = plan.paceSource {
            return String(localized: "\(source.note()). Pace Score \(vdot).")
        }
        return plan.usedBeginnerDefault
            ? String(localized: "Paces use a beginner Pace Score (\(vdot)). Add a VO₂ max reading or PB to refine.")
            : String(localized: "Paces tailored to Pace Score \(vdot).")
    }

    @ViewBuilder
    private var header: some View {
        if let runWalk = plan.runWalk {
            runWalkHeader(runWalk)
        } else {
            paceHeader
        }
    }

    private func runWalkHeader(_ runWalk: RunWalkProgress) -> some View {
        let first = runWalk.stages.first?.week ?? 0
        return VStack(alignment: .leading, spacing: 10) {
            ChipRow {
                PlanChip("\(plan.weekCount - first) weeks", icon: "calendar")
                PlanChip("\(RunWalkPlanner.sessionDaysText(anchor: plan.longRunDay))", icon: "figure.run")
            }
            Text("Each session goes by time, with no pace to hit: go slow enough to talk. It starts and ends with a 5 min walk.")
            Text("The next week starts when this one's three sessions are done, not when the calendar says so. You can repeat any week.")
            if first > 0 {
                Text("You start at week \(first + 1), from your longest run of the last 90 days.")
            }
        }
        .font(.system(.subheadline, design: .rounded))
        .foregroundStyle(.secondary)
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// The week's three sessions are the same, so it's one line, not seven.
    private func runWalkWeekCard(_ week: TrainingWeek) -> some View {
        let isCurrent = !showsSelectButton && plan.currentWeekIndex() == week.index - 1
        return VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text("Week \(week.index)")
                    .font(.system(.headline, design: .rounded, weight: .semibold))
                if isCurrent {
                    Text("You're here")
                        .font(.system(.caption, design: .rounded, weight: .semibold))
                        .foregroundStyle(Color.accentColor)
                }
                Spacer()
                if let minutes = week.runWalkMinutes {
                    Text("\(week.runCount) × \(minutes) min")
                        .font(.system(.subheadline, design: .rounded, weight: .medium))
                        .foregroundStyle(.secondary)
                }
            }
            if let structure = week.runWalkStructure {
                Text(structure)
                    .font(.system(.subheadline, design: .rounded))
                    .foregroundStyle(.secondary)
            }
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: CornerRadius.card, style: .continuous))
        .accessibilityElement(children: .combine)
    }

    private var paceHeader: some View {
        VStack(alignment: .leading, spacing: 10) {
            ChipRow {
                PlanChip("\(plan.weekCount) weeks", icon: "calendar")
                PlanChip("\(plan.tier.runsPerWeek) runs/wk", icon: "figure.run")
                PlanChip("Long: \(plan.longRunDay.shortName)", icon: "flame.fill")
                if let kit = plan.crossTraining {
                    PlanChip("\(kit.displayName)", icon: "dumbbell.fill")
                }
            }
            HStack(spacing: 6) {
                Image(systemName: plan.usedBeginnerDefault ? "info.circle" : "speedometer")
                    .font(.system(.caption, weight: .semibold))
                    .foregroundStyle(.secondary)
                Text(paceSourceText)
                    .font(.system(.caption, design: .rounded))
                    .foregroundStyle(.secondary)
            }
            if plan.startsLater() {
                HStack(spacing: 6) {
                    Image(systemName: "calendar.badge.clock")
                        .font(.system(.caption, weight: .semibold))
                        .foregroundStyle(.secondary)
                    Text("Starts \(plan.firstDayText(long: true)), so it ends on race day.")
                        .font(.system(.caption, design: .rounded))
                        .foregroundStyle(.secondary)
                }
            }
            if let shortfall = plan.buildShortfall {
                // A warning when a later race date would fix it; otherwise
                // it's how the plan is built, so just information.
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Image(systemName: shortfall.laterRaceDateHelps ? "exclamationmark.triangle.fill" : "info.circle")
                        .font(.system(.caption, weight: .semibold))
                        .foregroundStyle(shortfall.laterRaceDateHelps ? BrandPalette.cautionText : Color.secondary)
                    Text(Self.shortfallText(shortfall))
                        .font(.system(.caption, design: .rounded))
                        .foregroundStyle(.secondary)
                }
                .accessibilityElement(children: .combine)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// Why the plan's longest run is short, and, when a race date cut its
    /// weeks, what would help.
    private static func shortfallText(_ shortfall: TrainingPlan.BuildShortfall,
                                      units: UnitFormatter = .runner) -> String {
        let longest = units.distance((shortfall.longestLongRunMeters / units.unit.meters).rounded() * units.unit.meters)
        let full = units.distance((shortfall.fullBuildLongRunMeters / units.unit.meters).rounded() * units.unit.meters)
        if shortfall.laterRaceDateHelps {
            return String(localized: "Too few weeks to build up from your recent runs: the longest run here is \(longest), where a full plan reaches \(full). A later race date gives it room.")
        }
        return String(localized: "Built up from your recent runs, 10% a week, the longest run here is \(longest), where a full build reaches \(full).")
    }

    // MARK: - Week card

    private func weekCard(_ week: TrainingWeek) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Week \(week.index)")
                    .font(.system(.headline, design: .rounded, weight: .semibold))
                Spacer()
                Text(units.distance((week.totalDistanceKm * 1000 / units.unit.meters).rounded() * units.unit.meters))
                    .font(.system(.subheadline, design: .rounded, weight: .medium))
                    .foregroundStyle(.secondary)
            }
            VStack(spacing: 4) {
                ForEach(week.days) { day in
                    dayRow(day)
                }
            }
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            RoundedRectangle(cornerRadius: CornerRadius.card, style: .continuous)
                .fill(Color(.secondarySystemGroupedBackground))
                .shadow(color: .black.opacity(0.05), radius: 8, x: 0, y: 2)
        }
    }

    private func dayRow(_ day: TrainingDay) -> some View {
        let stacks = typeSize.isAccessibilitySize
        let layout = stacks
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 2))
            : AnyLayout(HStackLayout(alignment: .top, spacing: 12))
        return layout {
            Text(day.weekday.shortName)
                .font(.system(.caption, design: .rounded, weight: .semibold))
                .foregroundStyle(.secondary)
                .frame(width: stacks ? nil : 36, alignment: .leading)

            VStack(alignment: .leading, spacing: 2) {
                // A strength-only day leads with its session, not "Rest".
                if !day.isStrengthOnly {
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text(day.workout.kind.displayName)
                            .font(.system(.subheadline, design: .rounded,
                                          weight: day.workout.kind.isKeySession ? .semibold : .regular))
                            .foregroundStyle(day.workout.kind == .rest ? .secondary : .primary)
                        if day.workout.kind != .rest {
                            Text("· \(day.workout.summary(in: units))")
                                .font(.system(.subheadline, design: .rounded))
                                .foregroundStyle(.secondary)
                                .lineLimit(2)
                        }
                    }
                    if let notes = day.workout.notes(in: units) {
                        Text(notes)
                            .font(.system(.caption, design: .rounded))
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                if let strength = day.strength {
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Image(systemName: "dumbbell.fill")
                            .font(.system(.caption, weight: .semibold))
                            .foregroundStyle(Color.accentColor)
                            .accessibilityHidden(true)
                        Text(day.isStrengthOnly ? "Strength" : "Then strength")
                            .font(.system(.subheadline, design: .rounded, weight: .semibold))
                        Text("· \(strength.summary)")
                            .font(.system(.subheadline, design: .rounded))
                            .foregroundStyle(.secondary)
                    }
                    Text(strength.notes)
                        .font(.system(.caption, design: .rounded))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, 4)
    }

    // MARK: - CTA

    private var selectButton: some View {
        Button {
            // Only a plan still running is worth a question.
            if let active = planStore.activePlan, !active.hasEnded(), !active.isRunWalkFinished {
                confirming = true
            } else {
                activate()
            }
        } label: {
            Label("Select this plan", systemImage: "checkmark.circle.fill")
                .font(.system(.title3, design: .rounded, weight: .semibold))
                .lineLimit(1)
                .minimumScaleFactor(0.5)
                .frame(maxWidth: .infinity)
        }
        .buttonStyle(.glassProminent)
        .controlSize(.large)
    }

    private func activate() {
        planStore.setActive(plan)
        if let todayVM { Task { await todayVM.planChanged() } }
        dismiss()
    }
}

#if DEBUG
private extension TrainingPlan {
    static var preview: TrainingPlan {
        TrainingPlanGenerator().generate(
            TrainingPlanInputs(
                goal: .halfMarathon,
                tier: .medium,
                longRunDay: .sunday,
                vo2Max: 49.2,
                personalBest: PersonalBest(durationSeconds: 5_482, year: 2024, distance: .halfMarathon)
            )
        )
    }
}

#Preview("Plan detail — back to running") {
    NavigationStack {
        TrainingPlanDetailView(plan: RunWalkPlanner.plan(.backToRunning, anchor: .sunday, longestRunSeconds: 1_800))
    }
    .environment(TrainingPlanStore.shared)
}

#Preview("Plan detail — Medium half") {
    NavigationStack {
        TrainingPlanDetailView(plan: .preview)
    }
    .environment(TrainingPlanStore.shared)
}

#Preview("Plan detail — Medium half with kettlebell") {
    NavigationStack {
        TrainingPlanDetailView(plan: TrainingPlanGenerator().generate(TrainingPlanInputs(
            goal: .halfMarathon, tier: .medium, vo2Max: 49.2, crossTraining: .kettlebell
        )))
    }
    .environment(TrainingPlanStore.shared)
}

#Preview("Plan detail — beginner's marathon, 8 weeks") {
    NavigationStack {
        TrainingPlanDetailView(plan: TrainingPlanGenerator().generate(TrainingPlanInputs(
            goal: .marathon, tier: .easy,
            goalDate: Calendar.current.date(byAdding: .day, value: 49, to: Date()),
            recentLongestRunMeters: 0
        )))
    }
    .environment(TrainingPlanStore.shared)
}
#endif
