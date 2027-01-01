// TodayView.swift
// Home screen, laid out like the Health app's Summary:
//   • Large "Today" title, the date and race countdown under it, and the
//     profile avatar top-right (it opens Profile as a sheet)
//   • The one hero surface: today's target on the night-sky blue, with
//     a running track in the corner
//   • "Recovery" and "Running" sections of Health-style metric cards with
//     mini charts
//
// Liquid Glass stays on the navigation layer (toolbar, tab bar), as in
// Health; the hero and the data cards are solid surfaces so the numbers
// stay crisp.

import SwiftUI
import MapKit
import CoreLocation

struct TodayView: View {

    @Environment(TodayViewModel.self) private var todayVM
    @Environment(ProfileStore.self) private var profileStore
    @Environment(TrainingPlanStore.self) private var planStore
    @Environment(AppNavigation.self) private var navigation

    @State private var profilePresented = false
    @State private var reasonsPresented = false
    /// The answer's buttons are open again after "Change".
    @State private var changingFeeling = false
    @Environment(\.openURL) private var openURL

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                dateLine
                    .padding(.horizontal, 4)
                    .padding(.bottom, 14)

                if todayVM.needsFirstRun {
                    firstRunCard
                } else {
                    heroButton
                    windowCard
                    minimumCard
                }

                runWalkCard
                fitnessWarning

                // After a break the runner is rested, so what's missing
                // comes before how recovered they are.
                if todayVM.trainingBreak != nil {
                    runningSection
                    recoverySection
                } else {
                    recoverySection
                    runningSection
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 32)
        }
        .background { ambientBackground }
        .refreshable { await todayVM.refresh() }
        .onReceive(NotificationCenter.default.publisher(for: .paceOffUnitsChanged)) { _ in
            Task { await todayVM.refresh() }
        }
        .onChange(of: RunWeatherService.shared.forecast) {
            Task { await todayVM.forecastChanged() }
        }
        .navigationTitle("Today")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button { profilePresented = true } label: {
                    ProfileAvatar(photo: profileStore.photo, name: profileStore.profile?.displayName)
                }
                .accessibilityLabel("Profile")
            }
        }
        .sheet(isPresented: $profilePresented) {
            NavigationStack {
                ProfileView()
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) {
                            Button("Done") { profilePresented = false }
                        }
                    }
            }
        }
        .sheet(isPresented: $reasonsPresented) { DayReasonsView(reasons: todayVM.reasons) }
        .navigationDestination(for: TodayDestination.self) { dest in
            switch dest {
            case .vo2Max: VO2MaxDetailView()
            case .hrv: HeartTrendDetailView(metric: .hrv)
            case .restingHeartRate: HeartTrendDetailView(metric: .restingHeartRate)
            case .week: WeekDetailView()
            case .readiness: ReadinessDetailView()
            }
        }
    }

    // MARK: - Backdrop

    /// The grouped system background with a soft wash of sky colour
    /// behind the title, like the tinted top of Health's Summary.
    private var ambientBackground: some View {
        ZStack(alignment: .top) {
            Color(.systemGroupedBackground)
            LinearGradient(
                colors: [BrandPalette.skyWash.opacity(0.5), BrandPalette.skyWash.opacity(0)],
                startPoint: .top,
                endPoint: .bottom
            )
            .frame(height: 420)
        }
        .ignoresSafeArea()
    }

    // MARK: - Date line

    /// "Monday, 26 October · Race in 9 weeks". The countdown keeps the
    /// reason for the push on screen whenever a race date is set.
    private var dateLine: some View {
        HStack(spacing: 0) {
            Text(Date().formatted(.dateTime.weekday(.wide).day().month(.wide)))
                .foregroundStyle(.secondary)
            if let countdown = goalCountdownLabel {
                Text(" · ")
                    .foregroundStyle(.secondary)
                Text(countdown)
                    .fontWeight(.semibold)
                    .foregroundStyle(BrandPalette.trackText)
            }
        }
        .font(.system(.subheadline, weight: .medium))
    }

    /// "Race in 12 weeks" / "Race in 4 days", or nil if no goal date is set.
    private var goalCountdownLabel: String? {
        guard let goalDate = profileStore.profile?.goalDate, goalDate > Date() else { return nil }
        let days = Calendar.current.dateComponents([.day], from: Date(), to: goalDate).day ?? 0
        if days <= 0 { return nil }
        if days < 14 {
            return days == 1 ? String(localized: "Race in 1 day") : String(localized: "Race in \(days) days")
        }
        let weeks = days / 7
        return weeks == 1 ? String(localized: "Race in 1 week") : String(localized: "Race in \(weeks) weeks")
    }

    // MARK: - Hero (today's target)

    /// The hero opens why today's run is what it is.
    @ViewBuilder
    private var heroButton: some View {
        if todayVM.reasons.isEmpty {
            heroCard
        } else {
            Button { reasonsPresented = true } label: { heroCard }
                .buttonStyle(HeroButtonStyle())
        }
    }

    private var heroCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("TODAY'S TARGET")
                        .font(.system(.caption, design: .rounded, weight: .semibold))
                        .kerning(1.1)
                        .foregroundStyle(.white.opacity(0.85))
                    if let runWalkPlan {
                        Text(runWalkPlan.displayName)
                            .font(.system(.caption2, design: .rounded, weight: .medium))
                            .foregroundStyle(.white.opacity(0.9))
                    } else if let goal = profileStore.profile?.goal {
                        Text("Toward \(goal.displayName)")
                            .font(.system(.caption2, design: .rounded, weight: .medium))
                            .foregroundStyle(.white.opacity(0.9))
                    }
                }
                Spacer(minLength: 8)
                // The tone counts days without a run, so after planned rest it would scold for nothing.
                if !todayVM.isMinimumDay, !todayVM.onlyRestSinceLastRun, runWalkPlan == nil, let tone = todayVM.target?.tone {
                    Text(tone.displayName.uppercased())
                        .font(.system(.caption2, design: .rounded, weight: .bold))
                        .kerning(0.8)
                        .foregroundStyle(.white)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(.black.opacity(0.18), in: Capsule())
                }
            }

            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(heroGoal?.number ?? (isPlanRestDay ? String(localized: "Rest") : "--"))
                    .scaledFont(size: 76, weight: .heavy, design: .rounded)
                    .foregroundStyle(.white)
                    .contentTransition(.numericText())
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                if let unit = heroGoal?.unit {
                    Text(unit)
                        .font(.system(.title2, design: .rounded, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.8))
                }
            }

            // The trailing inset keeps the copy clear of the track.
            Text(todayVM.voiceLine)
                .font(.system(.body, design: .rounded, weight: .medium))
                .foregroundStyle(.white)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.trailing, 96)
            if todayVM.voiceLineIsReworded {
                Label("Reworded by Apple Intelligence", systemImage: "sparkles")
                    .font(.system(.caption2, design: .rounded))
                    .foregroundStyle(.white.opacity(0.9))
                    .padding(.trailing, 96)
            }

            if let planLine {
                planLineRow(planLine)
            }
            if let capNote = todayVM.prescription?.capNote(in: units) {
                Text("\(capNote).")
                    .font(.system(.footnote, design: .rounded))
                    .foregroundStyle(.white.opacity(0.85))
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.trailing, 96)
            }
            if !todayVM.reasons.isEmpty {
                Label("Why this today", systemImage: "info.circle")
                    .font(.system(.footnote, design: .rounded, weight: .semibold))
                    .foregroundStyle(.white)
                    .padding(.top, 4)
                    .padding(.trailing, 96)
            }
        }
        .multilineTextAlignment(.leading)
        .heroSurface(trackSize: 150)
        .accessibilityElement(children: .combine)
    }

    // MARK: - When to run

    /// Under the hero, with the weather advice on: the hours to run in, as
    /// the morning push said them, the paces eased for the heat, which stay
    /// once no window is left, and Apple Weather's own link.
    @ViewBuilder
    private var windowCard: some View {
        let window = todayVM.runWindow
        let easedRun = todayVM.prescription.flatMap { $0.heat == nil || $0.isDone ? nil : $0 }
        if window != nil || easedRun != nil {
            VStack(alignment: .leading, spacing: 8) {
                VStack(alignment: .leading, spacing: 4) {
                    if let window {
                        Label("When to run", systemImage: "cloud.sun")
                            .font(.system(.headline, design: .rounded))
                        Text("\(window.reason).")
                            .font(.system(.subheadline, design: .rounded))
                    } else {
                        Label("Running in the heat", systemImage: "thermometer.sun")
                            .font(.system(.headline, design: .rounded))
                    }
                    if let easedRun, let heat = easedRun.heat, let run = easedRun.runWorkout {
                        Text("\(heat.note()): \(run.formattedPaceRange(in: units)).")
                            .font(.system(.subheadline, design: .rounded, weight: .semibold))
                    }
                    if window?.goByEffort == true, todayVM.prescription?.paceMaxSecPerKm != nil {
                        Text(RunWindow.effortNote)
                            .font(.system(.subheadline, design: .rounded, weight: .semibold))
                    }
                }
                .accessibilityElement(children: .combine)
                WeatherSourcesLink()
            }
            .fixedSize(horizontal: false, vertical: true)
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: CornerRadius.card, style: .continuous))
            .padding(.top, 12)
        }
    }

    // MARK: - Ten-minute minimum

    /// Under the hero, on a day with a run still ahead: swap it for ten easy
    /// minutes (`MinimumDay`). Once chosen, the way back, and after a few
    /// short days in a week, the way to an easier plan.
    @ViewBuilder
    private var minimumCard: some View {
        if todayVM.isMinimumDay, todayVM.prescription?.isDone == false {
            minimumRow(title: "Just 10 minutes today",
                       text: "They count as today's run. Feeling good out there? Keep going.",
                       button: "Undo", choosing: false)
        } else if todayVM.prescription?.canBeMinimum == true {
            minimumRow(title: "Not feeling it today?",
                       text: runWalkPlan == nil
                           ? "Run 10 easy minutes instead. The day still counts."
                           : "Run 10 easy minutes instead. The day still counts, and your plan waits for you.",
                       button: "Just 10 minutes", choosing: true)
        }
    }

    private func minimumRow(title: LocalizedStringKey, text: LocalizedStringKey,
                            button: LocalizedStringKey, choosing: Bool) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .font(.system(.headline, design: .rounded))
                Text(text)
                    .font(.system(.subheadline, design: .rounded))
                    .foregroundStyle(.secondary)
            }
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityElement(children: .combine)

            Button {
                Task { await todayVM.setMinimumDay(choosing) }
            } label: {
                Text(button)
                    .font(.system(.subheadline, design: .rounded, weight: .semibold))
            }
            .buttonStyle(.bordered)
            .controlSize(.large)

            if !choosing, shortDays >= MinimumDay.easierPlanFromDays, planStore.activePlan != nil, runWalkPlan == nil {
                Divider()
                Text("That's \(shortDays) short days in a week. An easier plan may suit you better right now.")
                    .font(.system(.subheadline, design: .rounded))
                    .fixedSize(horizontal: false, vertical: true)
                Button("See plans") { navigation.tab = .plan }
                    .font(.system(.subheadline, design: .rounded, weight: .semibold))
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: CornerRadius.card, style: .continuous))
        .padding(.top, 12)
    }

    private var shortDays: Int { MinimumDay.countInLastWeek(todayVM.minimumDays, today: Date()) }

    // MARK: - Run and walk plans

    /// The active run and walk plan, while it still has a week to go.
    private var runWalkPlan: TrainingPlan? {
        planStore.activePlan.flatMap { $0.runWalkWeek == nil ? nil : $0 }
    }

    /// The way back after a month without a run, when no plan is active,
    /// and the next plan once this one is done.
    @ViewBuilder
    private var runWalkCard: some View {
        if planStore.activePlan?.isRunWalkFinished == true {
            planPointer(title: "You can run 30 minutes",
                        text: "No walk breaks. The 5K plan picks up from here.", button: "See the 5K plan")
        } else if planStore.activePlan == nil, let days = todayVM.trainingBreak?.days,
                  days >= RunWalkPlanner.suggestedFromDays {
            planPointer(title: "There's a way back",
                        text: "Three short sessions a week, with walk breaks, starting from what you ran lately.",
                        button: "See the plan")
        } else if planStore.activePlan == nil, todayVM.needsFirstRun {
            planPointer(title: "Never run before?",
                        text: "Start with one-minute runs and walk breaks, three times a week.", button: "See the plan")
        }
    }

    private func planPointer(title: LocalizedStringKey, text: LocalizedStringKey,
                             button: LocalizedStringKey) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .font(.system(.headline, design: .rounded))
                Text(text)
                    .font(.system(.subheadline, design: .rounded))
                    .foregroundStyle(.secondary)
            }
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityElement(children: .combine)

            Button { navigation.tab = .plan } label: {
                Text(button)
                    .font(.system(.subheadline, design: .rounded, weight: .semibold))
            }
            .buttonStyle(.bordered)
            .controlSize(.large)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: CornerRadius.card, style: .continuous))
        .padding(.top, 12)
    }

    // MARK: - Fitness warning

    /// Under the hero when the runner has stopped running, or their VO₂ max
    /// is going down. One card at most; it opens the VO₂ max screen, which
    /// says what to do.
    @ViewBuilder
    private var fitnessWarning: some View {
        if let trainingBreak = todayVM.trainingBreak {
            warningCard(title: trainingBreak.headline, systemImage: "figure.run",
                        text: trainingBreak.message,
                        footnote: "Hurt or ill? Then rest comes first: tap Unwell below.")
        } else if !todayVM.needsFirstRun, todayVM.feeling != .unwell,
                  todayVM.vo2Drop != nil || todayVM.vo2IsFalling {
            warningCard(title: String(localized: "Your VO₂ max is falling"), systemImage: "arrow.down.right",
                        text: String(localized: "Your heart and muscles are using less oxygen, so the same pace gets harder. You can turn it around."),
                        footnote: nil)
        }
    }

    private func warningCard(title: String, systemImage: String, text: String,
                             footnote: LocalizedStringKey?) -> some View {
        NavigationLink(value: TodayDestination.vo2Max) {
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .firstTextBaseline) {
                    Label(title, systemImage: systemImage)
                        .font(.system(.headline, design: .rounded, weight: .bold))
                        .foregroundStyle(BrandPalette.stopText)
                    Spacer(minLength: 4)
                    Image(systemName: "chevron.right")
                        .font(.system(.footnote, weight: .semibold))
                        .foregroundStyle(.tertiary)
                        .accessibilityHidden(true)
                }
                Text(text)
                    .font(.system(.subheadline, design: .rounded))
                if let drop = todayVM.vo2Drop {
                    Text(drop.sentence)
                        .font(.system(.subheadline, design: .rounded, weight: .semibold))
                }
                if let footnote {
                    Text(footnote)
                        .font(.system(.footnote, design: .rounded))
                        .foregroundStyle(.secondary)
                }
            }
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: CornerRadius.card, style: .continuous))
            .accessibilityElement(children: .combine)
        }
        .buttonStyle(.plain)
        .padding(.top, 12)
    }

    // MARK: - First run

    /// In the hero's place while Health holds no run: what Runlark needs,
    /// how to log a run, and where to check its access. HealthKit never
    /// says whether read access was denied, so the access hint is always
    /// there.
    private var firstRunCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("GET STARTED")
                .font(.system(.caption, design: .rounded, weight: .semibold))
                .kerning(1.1)
                .foregroundStyle(.white.opacity(0.85))

            Text("Log your first run")
                .font(.system(.title, design: .rounded, weight: .heavy))
                .foregroundStyle(.white)

            Text("Runlark sets each day's target from your runs in Apple Health. Record a run with Apple Watch, the Fitness app or any app that saves workouts to Health, and your first target appears here.")
                .font(.system(.body, design: .rounded, weight: .medium))
                .foregroundStyle(.white)
                .fixedSize(horizontal: false, vertical: true)

            Text("Already running but nothing shows? Runlark may not be allowed to read your workouts. In the Health app, open your profile, then Apps, then Runlark, and turn on Workouts.")
                .font(.system(.footnote, design: .rounded))
                .foregroundStyle(.white.opacity(0.85))
                .fixedSize(horizontal: false, vertical: true)
                .padding(.trailing, 72)

            Button {
                if let url = URL(string: "x-apple-health://") { openURL(url) }
            } label: {
                Label("Open Health", systemImage: "heart.text.square")
                    .font(.system(.subheadline, design: .rounded, weight: .semibold))
                    .foregroundStyle(BrandPalette.midnight)
            }
            .buttonStyle(.borderedProminent)
            .tint(.white)
            .padding(.top, 2)

            if let planLine {
                planLineRow(planLine)
            }
        }
        .heroSurface(trackSize: 120)
    }

    /// What the day asks for: the prescription's distance ("8", "10.8") or
    /// minutes, else the target's whole km. Nil on a plan rest day and
    /// before any target.
    private var heroGoal: (number: String, unit: String)? {
        if let prescription = todayVM.prescription {
            if let minutes = prescription.minutes { return ("\(minutes)", String(localized: "min")) }
            return prescription.distanceText(in: units).map { ($0, units.unit.symbol) }
        }
        return todayVM.target.map {
            ("\(units.wholeUnits($0.distanceMeters, capMeters: $0.capMeters))", units.unit.symbol)
        }
    }

    /// The runner's unit (kilometres or miles).
    private var units: UnitFormatter { .runner }

    private var isPlanRestDay: Bool {
        guard let kind = todayVM.prescription?.kind else { return false }
        return kind == .rest || kind == .strength
    }

    /// Today's plan workout under the hero's copy, on a glowing track dot.
    private func planLineRow(_ line: String) -> some View {
        HStack(spacing: 7) {
            Circle()
                .fill(BrandPalette.trackLight)
                .frame(width: 7, height: 7)
                .shadow(color: BrandPalette.trackLight, radius: 4)
            Text(line)
                .font(.system(.footnote, design: .rounded, weight: .semibold))
                .foregroundStyle(.white.opacity(0.92))
        }
        .padding(.top, 4)
        .padding(.trailing, 96)
    }

    /// "Half Marathon plan · Tempo", "… · Tempo + strength", "Strength day
    /// in your plan · Kettlebell" or "Rest day in your plan". Nil when no
    /// plan is active today.
    private var planLine: String? {
        guard let plan = planStore.activePlan, let day = plan.todayDay() else { return nil }
        let tick = todayVM.strengthDoneToday ? " ✓" : ""
        if day.workout.kind == .rest {
            return day.strength.map { String(localized: "Strength day in your plan · \($0.equipment.displayName)\(tick)") }
                ?? String(localized: "Rest day in your plan")
        }
        var line: String
        if plan.runWalk != nil, let week = plan.currentWeekIndex() {
            line = String(localized: "\(day.workout.kind.displayName) · Week \(week + 1) of \(plan.weekCount)")
        } else {
            line = String(localized: "\(plan.goal.displayName) plan · \(day.workout.kind.displayName)")
        }
        switch todayVM.prescription?.adjustment {
        case .easedForYellow?: line += String(localized: ", run easy today")
        case .cutForRed? where day.workout.runWalk != nil: line += String(localized: ", shorter today")
        case .cutForRed?: line += String(localized: ", cut to an easy run")
        case .easedAfterBreak?: line += String(localized: ", restarting easy")
        case .restForUnwell?: line += String(localized: ", rest today: you're unwell")
        case .minimumByChoice?: return line + String(localized: ", just 10 minutes today")
        case nil: break
        }
        if todayVM.prescription?.cappedAtMeters != nil {
            line += String(localized: " (plan: \(units.distanceOneDecimal(day.workout.distanceMeters)))")
        }
        return day.strength == nil ? line : String(localized: "\(line) + strength\(tick)")
    }

    // MARK: - Recovery

    @ViewBuilder
    private var recoverySection: some View {
        MetricSectionHeader(title: "Recovery")

        VStack(spacing: 10) {
            if !todayVM.needsFirstRun { checkInCard }
            if let readiness = todayVM.readiness {
                NavigationLink(value: TodayDestination.readiness) {
                    readinessCard(readiness)
                }
                .buttonStyle(.plain)
            }
            CardPair {
                NavigationLink(value: TodayDestination.hrv) {
                    MetricCard(
                        title: "HRV",
                        systemImage: "heart.fill",
                        tint: .pink,
                        showsChevron: true,
                        value: todayVM.yesterdayHRV.map { "\(Int($0.rounded()))" } ?? "--",
                        unit: "ms",
                        note: todayVM.yesterdayValuesDayName?.localizedCapitalized,
                        layout: .compact
                    ) {
                        if todayVM.hrvTrend.count > 1 {
                            Sparkline(points: todayVM.hrvTrend, tint: .pink)
                                .frame(height: 30)
                        }
                    }
                }
                .buttonStyle(.plain)

                NavigationLink(value: TodayDestination.restingHeartRate) {
                    MetricCard(
                        title: "Resting HR",
                        systemImage: "heart.fill",
                        tint: .pink,
                        showsChevron: true,
                        value: todayVM.latestRestingHeartRate.map { "\(Int($0.rounded()))" } ?? "--",
                        unit: "bpm",
                        note: todayVM.yesterdayAvgHeartRate.flatMap { avg in
                            todayVM.yesterdayValuesDayName.map { String(localized: "Avg \($0) \(Int(avg.rounded())) bpm") }
                        },
                        layout: .compact
                    ) {
                        if todayVM.restingHRTrend.count > 1 {
                            Sparkline(points: todayVM.restingHRTrend, tint: .pink)
                                .frame(height: 30)
                        }
                    }
                }
                .buttonStyle(.plain)
            }
        }
    }

    /// "How do you feel?": one optional tap, Fresh to Unwell, that joins
    /// readiness (`CheckIn`). Once answered it folds to one line with a
    /// way to change it. Skipping it changes nothing.
    @ViewBuilder
    private var checkInCard: some View {
        if let feeling = todayVM.feeling, !changingFeeling {
            HStack(spacing: 8) {
                Image(systemName: "hand.raised.fill")
                    .foregroundStyle(BrandPalette.trackText)
                    .accessibilityHidden(true)
                Text("You feel \(feeling.displayName.lowercased()) today")
                    .font(.system(.subheadline, design: .rounded, weight: .medium))
                Spacer()
                Button("Change") { changingFeeling = true }
                    .font(.system(.subheadline, design: .rounded, weight: .semibold))
                    .accessibilityLabel("Change how you feel")
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: CornerRadius.card, style: .continuous))
        } else {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Label("How do you feel?", systemImage: "hand.raised.fill")
                        .font(.system(.subheadline, design: .rounded, weight: .semibold))
                        .foregroundStyle(BrandPalette.trackText)
                    Spacer()
                    if todayVM.feeling != nil {
                        Button("Clear") {
                            changingFeeling = false
                            Task { await todayVM.answer(nil) }
                        }
                        .font(.system(.subheadline, design: .rounded))
                        .accessibilityLabel("Clear today's answer")
                    }
                }
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 92), spacing: 8)], spacing: 8) {
                    ForEach(CheckInFeeling.allCases, id: \.self) { option in
                        Button {
                            changingFeeling = false
                            Task { await todayVM.answer(option) }
                        } label: {
                            HStack(spacing: 4) {
                                if todayVM.feeling == option {
                                    Image(systemName: "checkmark")
                                        .accessibilityHidden(true)
                                }
                                Text(option.displayName)
                            }
                            .font(.system(.subheadline, design: .rounded, weight: .medium))
                            .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.bordered)
                        .tint(todayVM.feeling == option ? BrandPalette.trackText : .secondary)
                        .accessibilityAddTraits(todayVM.feeling == option ? .isSelected : [])
                    }
                }
                Text("Optional. It joins today's readiness with the watch.")
                    .font(.system(.caption, design: .rounded))
                    .foregroundStyle(.secondary)
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: CornerRadius.card, style: .continuous))
        }
    }

    /// Green / yellow / red verdict on today's recovery. Hidden entirely
    /// while there isn't enough HRV/RHR history for a trustworthy baseline.
    private func readinessCard(_ readiness: DailyReadiness) -> some View {
        MetricCard(
            title: "Readiness",
            systemImage: readinessSymbol(readiness.level),
            tint: readinessTint(readiness.level),
            detail: readiness.computedAt.formatted(date: .omitted, time: .shortened),
            showsChevron: true,
            value: readinessLabel(readiness.level),
            note: readiness.level == .green ? todayVM.trainingBreak?.restedNote ?? readiness.sentence : readiness.sentence
        ) {
            HStack(spacing: 6) {
                ForEach([ReadinessLevel.green, .yellow, .red], id: \.self) { level in
                    Circle()
                        .fill(level == readiness.level ? readinessDot(level) : Color(.tertiarySystemFill))
                        .frame(width: 12, height: 12)
                }
            }
            .padding(.bottom, 4)
            .accessibilityHidden(true)
        }
    }

    private func readinessLabel(_ level: ReadinessLevel) -> String {
        switch level {
        case .green: return String(localized: "Ready")
        case .yellow: return String(localized: "Ease off")
        case .red: return String(localized: "Rest")
        }
    }

    private func readinessSymbol(_ level: ReadinessLevel) -> String {
        switch level {
        case .green: return "checkmark.circle.fill"
        case .yellow: return "exclamationmark.circle.fill"
        case .red: return "moon.zzz.fill"
        }
    }

    /// Text tint for the card header. Yellow text is unreadable on a light
    /// card, so the yellow day reads in amber; the dot stays yellow.
    private func readinessTint(_ level: ReadinessLevel) -> Color {
        switch level {
        case .green: return BrandPalette.goodText
        case .yellow: return BrandPalette.cautionText
        case .red: return BrandPalette.stopText
        }
    }

    private func readinessDot(_ level: ReadinessLevel) -> Color {
        switch level {
        case .green: return .green
        case .yellow: return .yellow
        case .red: return .red
        }
    }

    // MARK: - Running

    @ViewBuilder
    private var runningSection: some View {
        MetricSectionHeader(title: "Running")

        VStack(spacing: 10) {
            if let run = todayVM.todayRun {
                NavigationLink {
                    RunDetailView(run: run)
                } label: {
                    todayRunCard(run)
                }
                .buttonStyle(.plain)
            }

            NavigationLink(value: TodayDestination.week) {
                MetricCard(
                    title: "Last 7 days",
                    systemImage: "figure.run",
                    tint: BrandPalette.trackText,
                    detail: streakLabel,
                    showsChevron: true,
                    value: units.numberOneDecimal(todayVM.weekTotalKm * 1000),
                    unit: units.unit.symbol
                ) {
                    DailyDistanceBars(days: todayVM.weekDistances)
                        .frame(width: 150, height: 64)
                }
            }
            .buttonStyle(.plain)

            CardPair {
                NavigationLink(value: TodayDestination.vo2Max) {
                    MetricCard(
                        title: "VO₂ max",
                        systemImage: "lungs.fill",
                        tint: BrandPalette.fitness,
                        showsChevron: true,
                        value: todayVM.currentVO2Max.map { $0.formatted(.number.precision(.fractionLength(1))) } ?? "--",
                        note: todayVM.vo2Standing?.position.displayName,
                        layout: .compact
                    ) {
                        if todayVM.vo2Trend.count > 1 {
                            Sparkline(points: todayVM.vo2Trend, tint: BrandPalette.fitness)
                                .frame(height: 30)
                        }
                    }
                }
                .buttonStyle(.plain)

                if let lastRun = todayVM.yesterday {
                    NavigationLink {
                        RunDetailView(run: lastRun)
                    } label: {
                        lastRunCard(showsChevron: true)
                    }
                    .buttonStyle(.plain)
                } else {
                    lastRunCard(showsChevron: false)
                }
            }
        }
    }

    /// The most recent run before today: how long ago and how far.
    private func lastRunCard(showsChevron: Bool) -> some View {
        MetricCard(
            title: "Last run",
            systemImage: "calendar",
            tint: BrandPalette.fitness,
            showsChevron: showsChevron,
            value: lastRunValue,
            note: todayVM.yesterday.map { units.distanceOneDecimal($0.distanceMeters) },
            layout: .compact
        )
    }

    /// "5-day streak", or nil before the first day of a streak.
    private var streakLabel: String? {
        let streak = todayVM.currentStreak
        guard streak > 0 else { return nil }
        return String(localized: "\(streak)-day streak")
    }

    /// How long ago the most recent run before today was: "Yesterday",
    /// "3 days ago".
    private var lastRunValue: String {
        guard let last = todayVM.lastRunDate else { return "--" }
        let cal = Calendar.current
        let days = cal.dateComponents(
            [.day],
            from: cal.startOfDay(for: last),
            to: cal.startOfDay(for: Date())
        ).day ?? 0
        switch days {
        case ..<1: return String(localized: "Today")
        case 1: return String(localized: "Yesterday")
        default: return String(localized: "\(days) days ago")
        }
    }

    // MARK: - Today's run

    private func todayRunCard(_ run: RunRecord) -> some View {
        // Judged against the day's prescription as the hero showed it: the
        // plan's run (85% of it counts), else the target's whole km (95%).
        let askedKm: Double
        if let prescription = todayVM.prescription {
            askedKm = prescription.distanceKm ?? 0
        } else {
            askedKm = Double(todayVM.target?.displayedDistanceKm ?? 0)
        }
        let actualKm = run.distanceKm
        let hit = askedKm > 0 && (todayVM.prescription?.isMet(by: run)
                                  ?? (actualKm >= askedKm * 0.95))
        let label: String
        let color: Color
        if let note = todayVM.todayNote {
            label = note.headline; color = note.verdict.color
        } else if hit {
            label = String(localized: "Target hit"); color = BrandPalette.goodText
        } else if askedKm == 0 {
            label = String(localized: "Logged"); color = BrandPalette.fitness
        } else if let seconds = todayVM.prescription?.doneSeconds {
            label = String(localized: "Short by \(Int(((seconds - run.durationSeconds) / 60).rounded(.up))) min")
            color = BrandPalette.cautionText
        } else {
            label = String(localized: "Short by \(units.distanceOneDecimal((askedKm - actualKm) * 1000))")
            color = BrandPalette.cautionText
        }

        var stats = "\(run.formattedDuration) · \(run.formattedPace(in: units))"
        if let hr = run.averageHeartRate {
            stats += " · \(Int(hr.rounded())) bpm"
        }

        return VStack(alignment: .leading, spacing: 12) {
            MetricCard(
                title: "Today's run",
                systemImage: "figure.run",
                tint: BrandPalette.trackText,
                detail: run.startDate.formatted(date: .omitted, time: .shortened),
                showsChevron: true,
                value: units.numberTwoDecimals(run.distanceMeters),
                unit: units.unit.symbol,
                note: stats
            ) {
                Text(label)
                    .font(.system(.caption, design: .rounded, weight: .bold))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(color.opacity(0.15), in: Capsule())
                    .foregroundStyle(color)
                    .padding(.bottom, 2)
            }

            // The whole note, its tip included, opens with the run.
            if let note = todayVM.todayNote {
                VStack(alignment: .leading, spacing: 6) {
                    Text(note.body)
                        .font(.system(.subheadline, design: .rounded))
                        .foregroundStyle(.primary)
                    if note.isReworded {
                        Label("Written by Apple Intelligence", systemImage: "sparkles")
                            .font(.system(.caption, design: .rounded))
                            .foregroundStyle(.secondary)
                    }
                }
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: CornerRadius.card, style: .continuous))
            }

            if !todayVM.todayRouteCoordinates.isEmpty {
                RouteMapPreview(coordinates: todayVM.todayRouteCoordinates)
                    .frame(height: 150)
                    .clipShape(RoundedRectangle(cornerRadius: CornerRadius.card, style: .continuous))
            }
        }
    }
}

// MARK: - Route preview

/// Static map of a route, fitted to the line. Not interactive: it sits
/// inside a card that is itself a link to the run's detail.
private struct RouteMapPreview: View {
    let coordinates: [CLLocationCoordinate2D]

    var body: some View {
        Map(initialPosition: .region(region), interactionModes: []) {
            MapPolyline(coordinates: coordinates)
                .stroke(
                    BrandPalette.track,
                    style: StrokeStyle(lineWidth: 4, lineCap: .round, lineJoin: .round)
                )
        }
        .mapStyle(.standard(pointsOfInterest: .excludingAll))
        .accessibilityHidden(true)
    }

    private var region: MKCoordinateRegion {
        var minLat = coordinates[0].latitude, maxLat = coordinates[0].latitude
        var minLng = coordinates[0].longitude, maxLng = coordinates[0].longitude
        for c in coordinates {
            minLat = min(minLat, c.latitude); maxLat = max(maxLat, c.latitude)
            minLng = min(minLng, c.longitude); maxLng = max(maxLng, c.longitude)
        }
        return MKCoordinateRegion(
            center: CLLocationCoordinate2D(latitude: (minLat + maxLat) / 2,
                                           longitude: (minLng + maxLng) / 2),
            span: MKCoordinateSpan(latitudeDelta: max((maxLat - minLat) * 1.5, 0.005),
                                   longitudeDelta: max((maxLng - minLng) * 1.5, 0.005))
        )
    }
}

// MARK: - Avatar

/// The profile photo in a circle, or the runner's initials on the track's
/// orange when there's no photo.
struct ProfileAvatar: View {
    let photo: UIImage?
    let name: String?

    var body: some View {
        Group {
            if let photo {
                Image(uiImage: photo)
                    .resizable()
                    .scaledToFill()
            } else if let initials {
                Text(initials)
                    .font(.system(.footnote, design: .rounded, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(BrandPalette.trackDeep)
            } else {
                Image(systemName: "person.crop.circle.fill")
                    .resizable()
                    .foregroundStyle(Color.accentColor)
            }
        }
        .frame(width: 32, height: 32)
        .clipShape(Circle())
    }

    private var initials: String? {
        let letters = (name ?? "")
            .split(separator: " ")
            .prefix(2)
            .compactMap(\.first)
        return letters.isEmpty ? nil : String(letters).uppercased()
    }
}

private enum TodayDestination: Hashable {
    case vo2Max
    case hrv
    case restingHeartRate
    case week
    case readiness
}

/// The hero as a button: it dims while pressed.
private struct HeroButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.opacity(configuration.isPressed ? 0.85 : 1)
    }
}

private extension View {
    /// The hero's surface: the night-sky gradient with a running track
    /// in the corner, rounded and lifted, as on Today's target card.
    func heroSurface(trackSize: CGFloat) -> some View {
        padding(20)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(alignment: .bottomTrailing) {
                ZStack(alignment: .bottomTrailing) {
                    BrandPalette.cardGradient
                    TrackBend(radius: 0.75, width: 0.27)
                        .frame(width: trackSize, height: trackSize)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: CornerRadius.hero, style: .continuous))
            .shadow(color: BrandPalette.midnight.opacity(0.25), radius: 16, x: 0, y: 8)
    }
}

#if DEBUG
#Preview("Today (populated)") {
    NavigationStack { TodayView() }
        .environment(TodayViewModel.preview())
        .environment(PreviewProfileStore.populated)
        .environment(TrainingPlanStore.shared)
        .environment(AppNavigation())
}

#Preview("Today (ran today)") {
    NavigationStack { TodayView() }
        .environment(TodayViewModel.preview(todayRun: .sample, streak: 5))
        .environment(PreviewProfileStore.populated)
        .environment(TrainingPlanStore.shared)
        .environment(AppNavigation())
}

#Preview("Today (reviewed run)") {
    NavigationStack { TodayView() }
        .environment(TodayViewModel.preview(todayRun: .sample, streak: 5, todayNote: .sample))
        .environment(PreviewProfileStore.populated)
        .environment(TrainingPlanStore.shared)
        .environment(AppNavigation())
}

#Preview("Today (run and walk plan)") {
    let session = RunWalkPlanner.weeks[3]
    let store = TrainingPlanStore.shared
    store.setActive(RunWalkPlanner.plan(.backToRunning, anchor: Weekday(date: Date()), longestRunSeconds: 1_800))
    return NavigationStack { TodayView() }
        .environment(TodayViewModel.preview(
            voiceLine: VoiceCopy().todayCard(for: .runWalk(session.structure)),
            planStatus: PlanDayStatus(workout: Workout(session), isCompleted: false)))
        .environment(PreviewProfileStore.populated)
        .environment(HealthKitService.shared)
        .environment(store)
        .environment(AppNavigation())
}

#Preview("Today (when to run)") {
    NavigationStack { TodayView() }
        .environment(TodayViewModel.preview(window: .sample))
        .environment(PreviewProfileStore.populated)
        .environment(TrainingPlanStore.shared)
        .environment(AppNavigation())
}

#Preview("Today (ten-minute minimum)") {
    NavigationStack { TodayView() }
        .environment(TodayViewModel.preview(
            voiceLine: "10 easy minutes. Getting out the door is the whole job.", minimumChosen: true))
        .environment(PreviewProfileStore.populated)
        .environment(TrainingPlanStore.shared)
        .environment(AppNavigation())
}

#Preview("Today (three weeks off)") {
    NavigationStack { TodayView() }
        .environment(TodayViewModel.preview(
            target: .sampleRestart, voiceLine: "23 days without a run. Fitness is fading. 3 km easy today.",
            vo2Max: 34.6, streak: 0, age: 44, readiness: .sampleGreen, daysOff: 23,
            vo2Drop: VO2MaxDrop(best: 37.4, current: 34.6, bestDate: Date(timeIntervalSinceNow: -70 * 86_400))
        ))
        .environment(PreviewProfileStore.populated)
        .environment(TrainingPlanStore.shared)
        .environment(AppNavigation())
}

#Preview("Today (rest day)") {
    NavigationStack { TodayView() }
        .environment(TodayViewModel.preview(readiness: .sampleRed))
        .environment(PreviewProfileStore.populated)
        .environment(TrainingPlanStore.shared)
        .environment(AppNavigation())
}

#Preview("Today (first run)") {
    NavigationStack { TodayView() }
        .environment(TodayViewModel.preview(
            target: nil, voiceLine: "", yesterday: nil, vo2Max: nil, streak: 0,
            hrv: nil, avgHR: nil, restingHR: nil, readiness: nil, trends: false,
            needsFirstRun: true
        ))
        .environment(PreviewProfileStore.populated)
        .environment(TrainingPlanStore.shared)
        .environment(AppNavigation())
}

#Preview("Today (cache from Thursday)") {
    NavigationStack { TodayView() }
        .environment(TodayViewModel.preview(yesterdayDayName: "Thursday"))
        .environment(PreviewProfileStore.populated)
        .environment(TrainingPlanStore.shared)
        .environment(AppNavigation())
}

#Preview("Today (largest text)") {
    NavigationStack { TodayView() }
        .environment(TodayViewModel.preview())
        .environment(PreviewProfileStore.populated)
        .environment(TrainingPlanStore.shared)
        .environment(AppNavigation())
        .environment(\.dynamicTypeSize, .accessibility3)
}

#Preview("Today (empty)") {
    NavigationStack { TodayView() }
        .environment(TodayViewModel())
        .environment(PreviewProfileStore.empty)
        .environment(TrainingPlanStore.shared)
        .environment(AppNavigation())
}
#endif
