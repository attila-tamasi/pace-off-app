// PlanTabView.swift
// The Plan tab. With an active plan: today's workout on the brand hero,
// this week's days with today marked, and the whole plan one tap away. A
// plan built for a far-off race that hasn't started yet says when it
// starts and previews its first week instead; one past its last day leads
// to the next.
// Without one: the plan picker, which flips this tab to the active plan
// as soon as a plan is selected.

import SwiftUI

struct PlanTabView: View {
    /// The runner's unit (kilometres or miles).
    private var units: UnitFormatter { .runner }

    @Environment(TrainingPlanStore.self) private var planStore

    var body: some View {
        if let plan = planStore.activePlan {
            if plan.isRunWalkFinished {
                RunWalkFinishedView(plan: plan)
            } else if plan.hasEnded() {
                PlanEndedView(plan: plan)
            } else {
                ActivePlanView(plan: plan)
            }
        } else {
            TrainingPlanPickerView()
        }
    }
}

private struct ActivePlanView: View {

    let plan: TrainingPlan

    @Environment(TrainingPlanStore.self) private var planStore
    @Environment(TodayViewModel.self) private var todayVM
    @Environment(\.dynamicTypeSize) private var typeSize

    @State private var settingsPresented = false
    @State private var changingWeek = false
    @State private var watch = WatchWorkoutScheduler.shared

    /// One clock read per render, so every part of the screen agrees on
    /// the day, even across midnight.
    let now = Date()
    private var weekIndex: Int? { plan.currentWeekIndex(today: now) }
    private var startsLater: Bool { plan.startsLater(today: now) }
    private var today: Weekday { Weekday(date: now) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                Text(subtitle)
                    .font(.system(.subheadline, weight: .medium))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 4)
                    .padding(.bottom, 14)

                todayHero

                if plan.runWalk != nil { runWalkCard }

                if let weekIndex {
                    MetricSectionHeader(title: "This week")
                    weekCard(plan.weeks[weekIndex], marksToday: true)
                } else if startsLater, let first = plan.weeks.first {
                    MetricSectionHeader(title: "First week")
                    weekCard(first, marksToday: false)
                }

                MetricSectionHeader(title: "Plan")
                planCard
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 32)
        }
        .background(Color(.systemGroupedBackground))
        .navigationTitle("Plan")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button { settingsPresented = true } label: {
                    Image(systemName: "slider.horizontal.3")
                }
                .accessibilityLabel("Plan settings")
            }
        }
        .sheet(isPresented: $settingsPresented) {
            TrainingPlanSettingsView()
        }
    }

    /// "Medium Half Marathon Plan · Week 3 of 12", or "· Starts 3 Mar"
    /// before it begins.
    private var subtitle: String {
        if startsLater {
            return String(localized: "\(plan.displayName) · Starts \(plan.firstDayText(today: now))")
        }
        guard let weekIndex else { return plan.displayName }
        return String(localized: "\(plan.displayName) · Week \(weekIndex + 1) of \(plan.weekCount)")
    }

    // MARK: - Run and walk

    /// The week's sessions done, what happens next, and the way to do a
    /// week again. A run and walk plan waits for the runner, so this says
    /// how many are left and never how many were missed.
    private var runWalkCard: some View {
        let done = plan.runWalkDaysDone(runs: todayVM.recentRuns, today: now).count
        let total = RunWalkPlanner.sessionsPerWeek
        return VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 6) {
                ForEach(0..<total, id: \.self) { index in
                    Image(systemName: index < done ? "checkmark.circle.fill" : "circle")
                        .foregroundStyle(index < done ? BrandPalette.goodText : Color.secondary)
                }
                Text("\(done) of \(total) sessions done")
                    .font(.system(.headline, design: .rounded))
                    .padding(.leading, 4)
            }
            .accessibilityElement(children: .combine)

            Text(runWalkNote(done: done, total: total))
                .font(.system(.subheadline, design: .rounded))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            Button { changingWeek = true } label: {
                Text("Repeat a week")
                    .font(.system(.subheadline, design: .rounded, weight: .semibold))
            }
            .buttonStyle(.bordered)
            .controlSize(.large)
            .confirmationDialog("Which week do you want to do again?", isPresented: $changingWeek, titleVisibility: .visible) {
                ForEach(repeatableWeeks, id: \.self) { week in
                    Button("Week \(week + 1): \(plan.weeks[week].runWalkStructure ?? "")") { startAgain(week) }
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("Its three sessions start again. Your runs stay in Health.")
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: CornerRadius.card, style: .continuous))
        .padding(.top, 12)
    }

    private func runWalkNote(done: Int, total: Int) -> String {
        if let next = plan.runWalkWeek, next != weekIndex {
            return next > (weekIndex ?? 0)
                ? String(localized: "Week done. Week \(next + 1) starts with your next session.")
                : String(localized: "Week \(next + 1) starts again with your next session.")
        }
        if done == 0, plan.runWalk?.stage(on: now)?.afterBreak == true {
            return String(localized: "You were away, so the plan went back a little. Start here and it builds up again.")
        }
        return String(localized: "The next week starts when these three are done, however long that takes.")
    }

    /// This week and every one before it, the latest first.
    private var repeatableWeeks: [Int] {
        guard let latest = [plan.runWalkWeek, weekIndex].compactMap({ $0 }).max() else { return [] }
        return Array((0...latest).reversed())
    }

    private func startAgain(_ week: Int) {
        planStore.moveRunWalk(toWeek: week, runs: todayVM.recentRuns)
        Task { await todayVM.planChanged() }
    }

    // MARK: - Today

    private var todayHero: some View {
        let day = plan.todayDay(today: now)
        let workout = day?.workout
        let strength = startsLater ? nil : day?.strength

        return VStack(alignment: .leading, spacing: 8) {
            Text("TODAY")
                .font(.system(.caption, design: .rounded, weight: .semibold))
                .kerning(1.1)
                .foregroundStyle(.white.opacity(0.85))

            Text(heroTitle(workout, strength: strength))
                .scaledFont(size: 40, weight: .heavy, design: .rounded)
                .foregroundStyle(.white)
                .lineLimit(1)
                .minimumScaleFactor(0.6)

            Text(heroDetail(workout, strength: strength))
                .font(.system(.body, design: .rounded, weight: .medium))
                .foregroundStyle(.white)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.trailing, 120)

            if let notes = workout?.notes(in: .runner), workout?.kind != .rest {
                Text(notes)
                    .font(.system(.footnote, design: .rounded))
                    .foregroundStyle(.white.opacity(0.85))
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.trailing, 120)
            }

            if let strength {
                // After the run on a run day; the day's whole session on a
                // strength-only day.
                Text(workout?.kind == .rest ? strength.notes : String(localized: "Then strength, \(strength.summary): \(strength.notes)"))
                    .font(.system(.footnote, design: .rounded))
                    .foregroundStyle(.white.opacity(0.85))
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.trailing, 120)
            }
        }
        .padding(20)
        .frame(maxWidth: .infinity, minHeight: 170, alignment: .topLeading)
        .background(alignment: .bottomTrailing) {
            ZStack(alignment: .bottomTrailing) {
                BrandPalette.cardGradient
                TrackBend(radius: 0.75, width: 0.27)
                    .frame(width: 150, height: 150)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: CornerRadius.hero, style: .continuous))
        .shadow(color: BrandPalette.midnight.opacity(0.25), radius: 16, x: 0, y: 8)
        .accessibilityElement(children: .combine)
    }

    private func heroTitle(_ workout: Workout?, strength: StrengthSession?) -> String {
        if startsLater { return String(localized: "Starts \(plan.firstDayText(today: now))") }
        guard let workout else { return String(localized: "No session") }
        if workout.kind == .rest { return strength == nil ? String(localized: "Rest day") : String(localized: "Strength") }
        return workout.kind.displayName
    }

    private func heroDetail(_ workout: Workout?, strength: StrengthSession?) -> String {
        if startsLater {
            return String(localized: "Week 1 of \(plan.weekCount) begins on \(plan.firstDayText(long: true, today: now)), so the plan ends on race day. Until then, Today's target keeps you running.")
        }
        guard let workout else {
            return String(localized: "Nothing planned today.")
        }
        if workout.kind == .rest {
            return strength.map { String(localized: "\($0.summary). No run today.") } ?? String(localized: "Recovery is part of the plan.")
        }
        return workout.summary(in: .runner)
    }

    // MARK: - This week

    private func weekCard(_ week: TrainingWeek, marksToday: Bool) -> some View {
        VStack(spacing: 0) {
            ForEach(week.days) { day in
                dayRow(day, marksToday: marksToday)
                if day.id != week.days.last?.id {
                    Divider().padding(.leading, 64)
                }
            }
        }
        .background(
            Color(.secondarySystemGroupedBackground),
            in: RoundedRectangle(cornerRadius: CornerRadius.card, style: .continuous)
        )
    }

    private func dayRow(_ day: TrainingDay, marksToday: Bool) -> some View {
        let isToday = marksToday && day.weekday == today
        let isRest = day.workout.kind == .rest && day.strength == nil

        let stacks = typeSize.isAccessibilitySize
        let layout = stacks
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
            : AnyLayout(HStackLayout(spacing: 12))

        return layout {
            Text(day.weekday.shortName)
                .font(.system(.footnote, design: .rounded, weight: .bold))
                .foregroundStyle(isToday ? Color.white : Color.secondary)
                .padding(.horizontal, stacks && isToday ? 12 : 0)
                .frame(width: stacks ? nil : 40, height: stacks ? nil : 28)
                .background {
                    if isToday {
                        Capsule().fill(BrandPalette.ember)
                    }
                }

            VStack(alignment: .leading, spacing: 2) {
                Text(day.isStrengthOnly ? String(localized: "Strength") : day.workout.kind.displayName)
                    .font(.system(.subheadline, weight: isRest ? .regular : .semibold))
                    .foregroundStyle(isRest ? .secondary : .primary)
                if day.workout.kind != .rest {
                    Text(day.workout.summary(in: .runner))
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                if let strength = day.strength {
                    Label(day.isStrengthOnly ? strength.summary : String(localized: "Then \(strength.summary)"),
                          systemImage: "dumbbell.fill")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }

            .frame(maxWidth: .infinity, alignment: .leading)

            if day.workout.kind.isKeySession {
                Circle()
                    .fill(BrandPalette.track)
                    .frame(width: 8, height: 8)
                    .accessibilityLabel("Key session")
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isToday ? .isSelected : [])
    }

    // MARK: - Plan

    private var planCard: some View {
        VStack(spacing: 0) {
            NavigationLink {
                TrainingPlanDetailView(plan: plan, showsSelectButton: false)
            } label: {
                planRow("All weeks", value: "\(plan.weekCount)", showsChevron: true)
            }
            .buttonStyle(.plain)
            Divider().padding(.leading, 16)
            if startsLater {
                planRow("Starts", value: plan.firstDayText(today: now))
            } else {
                planRow("Weeks left", value: "\(plan.weeksRemaining(today: now))")
            }
            Divider().padding(.leading, 16)
            planRow("Runs per week", value: "\(plan.tier.runsPerWeek)")
            Divider().padding(.leading, 16)
            if plan.runWalk != nil {
                planRow("Run days", value: RunWalkPlanner.sessionDaysText(anchor: plan.longRunDay))
            } else {
                planRow("Long run", value: plan.longRunDay.displayName)
            }
            if let kit = plan.crossTraining {
                Divider().padding(.leading, 16)
                planRow("Strength per week",
                        value: "\(TrainingPlanGenerator.strengthSessionsPerWeek(tier: plan.tier)) · \(kit.displayName)")
            }
            if watch.isSupported {
                Divider().padding(.leading, 16)
                watchRow
            }
        }
        .background(
            Color(.secondarySystemGroupedBackground),
            in: RoundedRectangle(cornerRadius: CornerRadius.card, style: .continuous)
        )
    }

    /// "Send workouts to Apple Watch": the next seven days' runs go to the
    /// Workout app on the watch, with pace alerts.
    private var watchRow: some View {
        VStack(alignment: .leading, spacing: 4) {
            Toggle("Send workouts to Apple Watch", isOn: Binding(
                get: { watch.isEnabled },
                set: { on in Task { await watch.setEnabled(on) } }
            ))
            Text(watch.isDenied
                 ? "Runlark isn't allowed to schedule workouts. You can allow it in Settings."
                 : plan.runWalk == nil
                 ? "The next seven days' runs appear in the Workout app on your watch, with pace alerts."
                 : "The next seven days' sessions appear in the Workout app on your watch, which tells you when to run and when to walk.")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 11)
    }

    private func planRow(_ title: LocalizedStringKey, value: String, showsChevron: Bool = false) -> some View {
        HStack {
            Text(title)
                .foregroundStyle(.primary)
            Spacer()
            Text(value)
                .foregroundStyle(.secondary)
            if showsChevron {
                Image(systemName: "chevron.right")
                    .font(.system(.footnote, weight: .semibold))
                    .foregroundStyle(.tertiary)
            }
        }
        .font(.body)
        .padding(.horizontal, 16)
        .padding(.vertical, 13)
        .contentShape(Rectangle())
    }
}

// MARK: - A plan done

/// The closing card: what's finished, and the button to what comes next.
private struct PlanDoneHero<Destination: View>: View {

    let title: LocalizedStringKey
    let detail: LocalizedStringKey
    let action: LocalizedStringKey
    @ViewBuilder let destination: () -> Destination

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("PLAN DONE")
                .font(.system(.caption, design: .rounded, weight: .semibold))
                .kerning(1.1)
                .foregroundStyle(.white.opacity(0.85))
            Text(title)
                .font(.system(.title, design: .rounded, weight: .heavy))
                .foregroundStyle(.white)
                .fixedSize(horizontal: false, vertical: true)
            Text(detail)
                .font(.system(.body, design: .rounded, weight: .medium))
                .foregroundStyle(.white)
                .fixedSize(horizontal: false, vertical: true)
            NavigationLink(destination: destination) {
                Text(action)
                    .font(.system(.subheadline, design: .rounded, weight: .semibold))
                    .foregroundStyle(BrandPalette.midnight)
            }
            .buttonStyle(.borderedProminent)
            .tint(.white)
            .controlSize(.large)
            .padding(.top, 6)
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(BrandPalette.cardGradient)
        .clipShape(RoundedRectangle(cornerRadius: CornerRadius.hero, style: .continuous))
    }
}

/// In the active plan's place once its last day has passed: the way to
/// the next one, and the finished plan to look back on.
private struct PlanEndedView: View {

    let plan: TrainingPlan

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                PlanDoneHero(
                    title: "\(plan.displayName)",
                    detail: "Its \(plan.weekCount) weeks ended on \(plan.lastDay.formatted(.dateTime.day().month(.wide))). The next plan builds on your recent runs. Until you pick one, Today's target keeps you running.",
                    action: "Choose your next plan"
                ) {
                    TrainingPlanPickerView()
                }

                NavigationLink {
                    TrainingPlanDetailView(plan: plan, showsSelectButton: false)
                } label: {
                    Text("Look back at this plan")
                        .font(.system(.subheadline, design: .rounded, weight: .semibold))
                }
                .buttonStyle(.bordered)
                .controlSize(.large)
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 32)
        }
        .background(Color(.systemGroupedBackground))
        .navigationTitle("Plan")
    }
}

/// In the active plan's place once its last week is done: the 5K plan,
/// built from the runs that got the runner here.
private struct RunWalkFinishedView: View {

    let plan: TrainingPlan

    @Environment(ProfileStore.self) private var profileStore
    @Environment(TodayViewModel.self) private var todayVM

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                PlanDoneHero(
                    title: "30 minutes, no walk breaks",
                    detail: "You did every week. Next is 5 km: three runs a week, starting from the runs you just did.",
                    action: "See the 5K plan"
                ) {
                    TrainingPlanDetailView(plan: fiveK)
                }

                NavigationLink {
                    TrainingPlanPickerView()
                } label: {
                    Text("Choose another plan")
                        .font(.system(.subheadline, design: .rounded, weight: .semibold))
                }
                .buttonStyle(.bordered)
                .controlSize(.large)
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 32)
        }
        .background(Color(.systemGroupedBackground))
        .navigationTitle("Plan")
    }

    private var fiveK: TrainingPlan {
        TrainingPlanGenerator().generate(TrainingPlanInputs(
            goal: .fiveK, tier: .easy, longRunDay: plan.longRunDay,
            vo2Max: todayVM.currentVO2Max, personalBest: profileStore.profile?.personalBest,
            bestEfforts: BestEffortService.shared.log.bests,
            recentLongestRunMeters: TrainingPlanGenerator.longestRecentRunMeters(in: todayVM.recentRuns)))
    }
}

#if DEBUG
#Preview("Plan tab — run and walk") {
    let store = TrainingPlanStore.shared
    store.setActive(RunWalkPlanner.plan(.backToRunning, anchor: .sunday, longestRunSeconds: 1_800))
    return NavigationStack { PlanTabView() }
        .environment(store)
        .environment(PreviewProfileStore.populated)
        .environment(HealthKitService.shared)
        .environment(TodayViewModel.preview(daysOff: 40))
}

#Preview("Plan tab — active") {
    let store = TrainingPlanStore.shared
    store.setActive(
        TrainingPlanGenerator().generate(
            TrainingPlanInputs(
                goal: .halfMarathon,
                tier: .medium,
                longRunDay: .sunday,
                vo2Max: 49.2
            )
        )
    )
    return NavigationStack { PlanTabView() }
        .environment(store)
        .environment(PreviewProfileStore.populated)
        .environment(HealthKitService.shared)
        .environment(TodayViewModel.preview())
}

#Preview("Plan tab — ended") {
    let store = TrainingPlanStore.shared
    store.setActive(TrainingPlanGenerator().generate(TrainingPlanInputs(
        goal: .tenK, tier: .medium, vo2Max: 49.2, today: Date().addingTimeInterval(-26 * 7 * 86_400)
    )))
    return NavigationStack { PlanTabView() }
        .environment(store)
        .environment(PreviewProfileStore.populated)
        .environment(HealthKitService.shared)
        .environment(TodayViewModel.preview())
}

#Preview("Plan tab — starts later") {
    let store = TrainingPlanStore.shared
    store.setActive(
        TrainingPlanGenerator().generate(
            TrainingPlanInputs(
                goal: .marathon,
                tier: .medium,
                longRunDay: .sunday,
                vo2Max: 49.2,
                goalDate: Date().addingTimeInterval(26 * 7 * 86_400)
            )
        )
    )
    return NavigationStack { PlanTabView() }
        .environment(store)
        .environment(PreviewProfileStore.populated)
        .environment(HealthKitService.shared)
        .environment(TodayViewModel.preview())
}
#endif
