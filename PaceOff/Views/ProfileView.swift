// ProfileView.swift
// Profile, presented as a sheet from the avatar on Today (as in the Health
// app) — identity hero up top, goal & prediction in the middle, and a
// single Settings-app-style grouped list for everything else. The training
// plan has its own tab.

import SwiftUI

struct ProfileView: View {
    @Environment(ProfileStore.self) private var profileStore
    @Environment(AppleSignInService.self) private var appleSignIn
    @Environment(HealthKitService.self) private var health
    @Environment(NotificationScheduler.self) private var notifications

    @AppStorage(AppGroup.Keys.notificationMorningHour, store: AppGroup.sharedDefaults)

    private var morningHour: Int = DailyPushPlanner.Schedule.defaultMorningHour

    @AppStorage(AppGroup.Keys.notificationAfternoonHour, store: AppGroup.sharedDefaults)

    private var afternoonHour: Int = DailyPushPlanner.Schedule.defaultAfternoonHour

    @AppStorage(AppGroup.Keys.notificationsEnabled, store: AppGroup.sharedDefaults)
    private var pushesEnabled: Bool = true
    @AppStorage(AppGroup.Keys.rewordsNotes, store: AppGroup.sharedDefaults)
    private var rewordsNotes: Bool = true
    @State private var bestEfforts = BestEffortService.shared
    @State private var weather = RunWeatherService.shared
    /// What iOS allows, read when the section appears and after each ask.
    @State private var pushPermission: NotificationScheduler.Permission?
    @Environment(\.openURL) private var openURL

    /// Kilometres or miles (`DistanceUnit`); the locale's until chosen.
    @AppStorage(AppGroup.Keys.distanceUnit, store: AppGroup.sharedDefaults)
    private var distanceUnit: DistanceUnit = .default(for: .current)

    @AppStorage(AppGroup.Keys.notificationEveningHour, store: AppGroup.sharedDefaults)

    private var eveningHour: Int = DailyPushPlanner.Schedule.defaultEveningHour

    @State private var isEditing = false
    @State private var legalDocument: LegalDocument?
    @State private var confirmingSignOut = false
    @State private var confirmingDelete = false
    @State private var prediction: GoalPrediction?

    var body: some View {
        ScrollView {
            VStack(spacing: 20) {
                identityHero
                goalAndPredictionCard
                if !bestEfforts.log.bests.isEmpty { bestEffortsCard }
                preferencesList
                if profileStore.profile?.appleUserID != nil {
                    signOutButton
                        .padding(.top, 4)
                }
                deleteDataButton
            }
            .padding(20)
        }
        .task(id: predictionKey) { await refreshPrediction() }
        .background(Color(.systemGroupedBackground))
        .navigationTitle("Profile")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                Button("Edit") { isEditing = true }
            }
        }
        .sheet(isPresented: $isEditing) {
            ProfileEditView(
                profile: profileStore.profile ?? UserProfile(),
                photo: profileStore.photo
            )
            .environment(profileStore)
        }
        .sheet(item: $legalDocument) { doc in
            LegalView(document: doc)
        }
        .confirmationDialog("Sign out of Pace Off?",
                            isPresented: $confirmingSignOut,
                            titleVisibility: .visible) {
            Button("Sign Out", role: .destructive) {
                profileStore.signOut()
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Signing out deletes everything Pace Off keeps on this device: your profile, plan, settings and cached Health data, and any scheduled pushes. Apple Health data is not touched.")
        }
        .confirmationDialog("Delete all your Pace Off data?",
                            isPresented: $confirmingDelete,
                            titleVisibility: .visible) {
            Button("Delete My Data", role: .destructive) {
                profileStore.deleteAllData()
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This deletes your profile, photo, training plan, settings and cached Health data from this device and its widget, cancels every push, and returns you to the start. It can't be undone. Your runs stay in Apple Health.")
        }
    }

    // MARK: - Identity hero

    private var identityHero: some View {
        VStack(spacing: 14) {
            avatar
            VStack(spacing: 2) {
                Text(displayName)
                    .font(.system(.title, design: .rounded, weight: .bold))
                if let subtitle = identitySubtitle {
                    Text(subtitle)
                        .font(.system(.subheadline, design: .rounded))
                        .foregroundStyle(.secondary)
                }
            }
            if case .signedIn = appleSignIn.state {
                signedInBadge
            }
        }
        .padding(.vertical, 22)
        .padding(.horizontal, 18)
        .frame(maxWidth: .infinity)
        .background {
            RoundedRectangle(cornerRadius: CornerRadius.hero, style: .continuous)
                .fill(LinearGradient(
                    colors: [Color.accentColor.opacity(0.12), Color(.systemBackground)],
                    startPoint: .top,
                    endPoint: .bottom
                ))
                .overlay(
                    RoundedRectangle(cornerRadius: CornerRadius.hero, style: .continuous)
                        .strokeBorder(Color.accentColor.opacity(0.18), lineWidth: 1)
                )
                .shadow(color: .black.opacity(0.06), radius: 12, x: 0, y: 4)
        }
    }

    private var avatar: some View {
        Group {
            if let photo = profileStore.photo {
                Image(uiImage: photo)
                    .resizable()
                    .scaledToFill()
            } else {
                ZStack {
                    Circle().fill(Color.accentColor.opacity(0.15))
                    Image(systemName: "person.fill")
                        .scaledFont(size: 52, weight: .regular)
                        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                        .foregroundStyle(Color.accentColor)
                }
            }
        }
        .frame(width: 116, height: 116)
        .clipShape(Circle())
        .overlay(Circle().stroke(.background, lineWidth: 3))
        .shadow(color: .black.opacity(0.10), radius: 8, x: 0, y: 3)
    }

    private var displayName: String {
        let name = profileStore.profile?.displayName.trimmingCharacters(in: .whitespaces) ?? ""
        return name.isEmpty ? String(localized: "Runner") : name
    }

    /// Age only: the goal, PB and race day each have their one place, in
    /// the goal card below.
    private var identitySubtitle: String? {
        profileStore.profile?.age().map { String(localized: "\($0) yrs") }
    }

    /// Everything the prediction depends on. When any of it changes,
    /// including a fresh Health read, the prediction is worked out again.
    private struct PredictionKey: Equatable {
        let goal: RunningGoal?
        let goalDate: Date?
        let personalBest: PersonalBest?
        let birthday: Date?
        let healthSyncedAt: Date?
    }

    private var predictionKey: PredictionKey {
        PredictionKey(goal: profileStore.profile?.goal,
                      goalDate: profileStore.profile?.goalDate,
                      personalBest: profileStore.profile?.personalBest,
                      birthday: profileStore.profile?.birthday,
                      healthSyncedAt: health.lastSyncedAt)
    }

    private var signedInBadge: some View {
        HStack(spacing: 6) {
            Image(systemName: "applelogo")
                .font(.system(.caption, weight: .semibold))
            Text("Signed in with Apple")
                .font(.system(.caption, design: .rounded, weight: .semibold))
        }
        .foregroundStyle(.secondary)
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(Capsule().fill(Color(.systemBackground).opacity(0.7)))
        .overlay(Capsule().strokeBorder(Color.secondary.opacity(0.12), lineWidth: 1))
    }

    // MARK: - Goal + prediction

    private var goalAndPredictionCard: some View {
        let goal = profileStore.profile?.goal ?? .tenK
        let pb = profileStore.profile?.personalBest

        return card {
            VStack(alignment: .leading, spacing: 16) {

                // Header
                HStack {
                    cardLabel("GOAL", systemImage: "target")
                    Spacer()
                    if let countdown = GoalPrediction.countdown(to: profileStore.profile?.goalDate) {
                        Text(countdown == "today" ? "RACE TODAY" : "RACE IN \(countdown.uppercased())")
                            .font(.system(.caption2, design: .rounded, weight: .bold))
                            .kerning(0.8)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(Capsule().fill(Color.accentColor.opacity(0.15)))
                            .foregroundStyle(Color.accentColor)
                    }
                }

                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(goal.displayName)
                        .scaledFont(size: 30, weight: .bold, design: .rounded)
                        .lineLimit(1)
                        .minimumScaleFactor(0.5)
                    Text(UnitFormatter.runner.distanceOneDecimal(goal.distanceMeters))
                        .font(.system(.subheadline, design: .rounded, weight: .medium))
                        .foregroundStyle(.secondary)
                }

                Divider()

                // PB
                if let pb {
                    HStack(alignment: .firstTextBaseline) {
                        if let distance = pb.distance {
                            cardLabel("PB · \(distance.shortName)", systemImage: "trophy.fill")
                        } else {
                            cardLabel("PB", systemImage: "trophy.fill")
                        }
                        Spacer()
                        Text(pb.distance == nil
                             ? "\(pb.formattedTime) · set its distance in Edit"
                             : "\(pb.formattedTime) · \(String(pb.year))")
                            .font(.system(.subheadline, design: .rounded, weight: .semibold))
                            .foregroundStyle(.secondary)
                    }
                } else {
                    HStack {
                        cardLabel("PB", systemImage: "trophy.fill")
                        Spacer()
                        Text("Not logged")
                            .font(.system(.subheadline, design: .rounded))
                            .foregroundStyle(.tertiary)
                    }
                }

                // Projection
                if let prediction {
                    Divider()
                    predictionInline(prediction)
                }
            }
        }
    }

    @ViewBuilder
    private func predictionInline(_ p: GoalPrediction) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                cardLabel("PROJECTED", systemImage: "wand.and.stars")
                Spacer()
                Text("Confidence: \(p.confidence.displayName)")
                    .font(.system(.caption2, design: .rounded, weight: .semibold))
                    .foregroundStyle(.tertiary)
            }

            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(p.formattedProjectedTime)
                    .scaledFont(size: 38, weight: .bold, design: .rounded)
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                    .contentTransition(.numericText())
                Text(p.formattedProjectedPace)
                    .font(.system(.subheadline, design: .rounded, weight: .medium))
                    .foregroundStyle(.secondary)
            }

            // Annotations — only render the ones we actually have.
            VStack(alignment: .leading, spacing: 4) {
                if let gap = p.formattedGapToPersonalBest {
                    annotation(
                        text: gap,
                        systemImage: (p.gapToPersonalBestSeconds ?? 0) < 0
                            ? "arrow.down.right"
                            : "arrow.up.right",
                        color: (p.gapToPersonalBestSeconds ?? 0) < 0 ? BrandPalette.goodText : BrandPalette.cautionText
                    )
                }
                if let vo2 = p.formattedVO2Adjustment {
                    annotation(text: vo2, systemImage: "waveform.path.ecg", color: BrandPalette.cautionText)
                }
                if let training = p.formattedTrainingImprovement {
                    annotation(text: training, systemImage: "figure.run", color: BrandPalette.goodText)
                }
                if let ageGraded = p.formattedAgeGradedEquivalent {
                    annotation(text: String(localized: "Age-graded equivalent \(ageGraded)"),
                               systemImage: "person.text.rectangle",
                               color: .secondary)
                }
            }

            Text(predictionBasisDescription(p.basis))
                .font(.system(.caption2, design: .rounded))
                .foregroundStyle(.tertiary)
                .padding(.top, 2)
        }
    }

    private func annotation(text: String, systemImage: String, color: Color) -> some View {
        HStack(spacing: 6) {
            Image(systemName: systemImage)
                .font(.system(.caption, weight: .semibold))
            Text(text)
                .font(.system(.caption, design: .rounded, weight: .medium))
        }
        .foregroundStyle(color)
    }

    private func predictionBasisDescription(_ basis: GoalPrediction.Basis) -> String {
        switch basis {
        case .recentRun(let distance, _):
            return String(localized: "Projected from your recent \(UnitFormatter.runner.distanceOneDecimal(distance)) run.")
        case .bestEffort(let effort):
            let day = effort.runStart.formatted(.dateTime.day().month(.abbreviated))
            return String(localized: "Projected from your \(effort.distance.displayName) best on \(day) (\(BestEffortLog.formatTime(effort.seconds))).")
        case .agedPersonalBest(let years):
            if years == 0 {
                return String(localized: "Anchored on this year's PB.")
            } else if years == 1 {
                return String(localized: "From a 1-year-old PB (light age decay applied).")
            } else {
                return String(localized: "From a \(years)-year-old PB (decayed for age).")
            }
        }
    }

    private func refreshPrediction() async {
        guard let profile = profileStore.profile else {
            prediction = nil
            return
        }
        let snapshot = await HealthDataCache.shared.load()
        let runs = snapshot?.runs ?? []
        let vo2 = snapshot?.vo2Max ?? []
        let age = profile.age() ?? snapshot?.userAge
        prediction = GoalPredictionService().predict(
            goal: profile.goal,
            runs: runs,
            age: age,
            personalBest: profile.personalBest,
            vo2MaxHistory: vo2,
            bestEfforts: BestEffortService.shared.log.bests,
            goalDate: profile.goalDate
        )
    }

    // MARK: - Account
    // MARK: - Preferences (collapsed Settings)

    private var preferencesList: some View {
        VStack(spacing: 0) {
            preferenceSectionHeader("PREFERENCES")
            VStack(spacing: 0) {
                // The pushes and their voice belong to the iPhone app.
                if !AppDevice.isStatisticsOnly {
                    notificationRow
                    divider
                    voiceRow
                    divider
                    notesRow
                    divider
                    weatherRow
                    divider
                }
                unitsRow
                divider
                healthRow
                divider
                ForEach(LegalDocument.allCases) { doc in
                    legalRow(doc)
                    if doc != LegalDocument.allCases.last { divider }
                }
                divider
                aboutRow
            }
            .background(
                RoundedRectangle(cornerRadius: CornerRadius.card, style: .continuous)
                    .fill(Color(.secondarySystemGroupedBackground))
                    .shadow(color: .black.opacity(0.05), radius: 8, x: 0, y: 2)
            )
        }
    }

    private func preferenceSectionHeader(_ text: LocalizedStringKey) -> some View {
        HStack {
            Text(text)
                .font(.system(.caption, design: .rounded, weight: .semibold))
                .kerning(1.1)
                .foregroundStyle(.secondary)
            Spacer()
        }
        .padding(.horizontal, 4)
        .padding(.bottom, 8)
    }

    private var divider: some View {
        Divider().padding(.leading, 56)
    }

    private var notificationRow: some View {
        DisclosureGroup {
            VStack(spacing: 10) {
                Toggle("Daily pushes", isOn: $pushesEnabled)
                    .font(.system(.subheadline, design: .rounded, weight: .medium))
                    .onChange(of: pushesEnabled) { _, on in
                        Task {
                            await notifications.pushesSwitched(on: on)
                            pushPermission = await notifications.permission()
                        }
                    }
                // iOS asks once: switching on asks if it never has. Once
                // it's been told no, only Settings can change it.
                if pushesEnabled, pushPermission == .denied {
                    Button {
                        if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                    } label: {
                        Label("Notifications are off for Pace Off in iOS. Open Settings", systemImage: "bell.slash")
                            .font(.system(.footnote, design: .rounded, weight: .medium))
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(Color.accentColor)
                }
                Group {
                    Stepper("Morning push: \(formatTime(of: .morning))",
                            value: $morningHour, in: 5...11)
                    Stepper("Afternoon: \(formatTime(of: .afternoon))",
                            value: $afternoonHour, in: 12...19)
                    Stepper("Evening last call: \(formatTime(of: .evening))",
                            value: $eveningHour, in: 19...23)
                }
                .disabled(!pushesEnabled)
                Text("Evening only fires if you've skipped at least one day this week.")
                    .font(.system(.caption, design: .rounded))
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Text("Where Apple Intelligence is available, it may reword a push on this iPhone. The numbers stay Pace Off's own.")
                    .font(.system(.caption, design: .rounded))
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.top, 8)
            .onChange(of: morningHour) { _, _ in Task { await notifications.rescheduleToday() } }
            .onChange(of: afternoonHour) { _, _ in Task { await notifications.rescheduleToday() } }
            .onChange(of: eveningHour) { _, _ in Task { await notifications.rescheduleToday() } }
            .task { pushPermission = await notifications.permission() }
        } label: {
            preferenceLabel(icon: "bell.badge.fill",
                            color: .red,
                            title: String(localized: "Notifications"),
                            value: String(localized: "Daily pushes"))
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
    }

    private var voiceRow: some View {
        preferenceRow(icon: "waveform",
                      color: .purple,
                      title: String(localized: "Voice"),
                      value: String(localized: "Drill Sergeant"))
    }

    /// Whether Apple Intelligence may reword the coach's notes. Dimmed
    /// where it can't.
    private var notesRow: some View {
        let isAvailable = CoachNarrator.shared.isAvailable
        return VStack(alignment: .leading, spacing: 8) {
            Toggle(isOn: $rewordsNotes) {
                preferenceLabel(icon: "sparkles", color: .indigo,
                                title: String(localized: "Notes by Apple Intelligence"), value: nil)
            }
            .disabled(!isAvailable)
            Text(isAvailable
                 ? "The coach's note after a run gets fresh words each time, written on this iPhone. The verdict and the numbers stay Pace Off's."
                 : "Apple Intelligence isn't available on this iPhone right now, so the coach's notes use Pace Off's own words.")
                .font(.system(.caption, design: .rounded))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
    }

    /// Off until turned on: that's when iOS asks for the location.
    private var weatherRow: some View {
        VStack(alignment: .leading, spacing: 8) {
            Toggle(isOn: Binding(get: { weather.isEnabled },
                                 set: { on in Task { await weather.setEnabled(on) } })) {
                preferenceLabel(icon: "cloud.sun.fill", color: .teal,
                                title: String(localized: "Weather-aware advice"), value: nil)
            }
            if weather.isDenied {
                Button {
                    if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                } label: {
                    Label("Location is off for Pace Off in iOS. Open Settings", systemImage: "location.slash")
                        .font(.system(.footnote, design: .rounded, weight: .medium))
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .buttonStyle(.plain)
                .foregroundStyle(Color.accentColor)
            }
            Text("The morning push says when to run, by the forecast for your approximate location. Only Apple Weather gets that location.")
                .font(.system(.caption, design: .rounded))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            WeatherSourcesLink()
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .onAppear { weather.checkPermission() }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.didBecomeActiveNotification)) { _ in
            weather.checkPermission()
        }
    }

    private var healthRow: some View {
        DisclosureGroup {
            VStack(alignment: .leading, spacing: 10) {
                Button {
                    Task { await health.requestAuthorization() }
                } label: {
                    Label("Re-request Health permissions", systemImage: "arrow.clockwise")
                        .font(.system(.subheadline, design: .rounded, weight: .medium))
                }
                .buttonStyle(.plain)
                .foregroundStyle(Color.accentColor)

                Link(destination: URL(string: "x-apple-health://")!) {
                    Label("Manage in the Health app", systemImage: "arrow.up.right.square")
                        .font(.system(.subheadline, design: .rounded, weight: .medium))
                }
                .foregroundStyle(Color.accentColor)

                Text("Age is read from Apple Health. Open Health → tap your profile → Health Details to set or change your date of birth.")
                    .font(.system(.caption, design: .rounded))
                    .foregroundStyle(.secondary)
            }
            .padding(.top, 8)
        } label: {
            preferenceLabel(icon: "heart.text.square.fill",
                            color: .pink,
                            title: String(localized: "Health"),
                            value: health.userAge().map { String(localized: "Age \($0)") } ?? String(localized: "Set in Health"))
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
    }

    private func legalRow(_ doc: LegalDocument) -> some View {
        Button { legalDocument = doc } label: {
            preferenceLabel(icon: "doc.text",
                            color: .gray,
                            title: doc.title,
                            value: nil,
                            showsChevron: true)
                .padding(.horizontal, 16)
                .padding(.vertical, 14)
        }
        .buttonStyle(.plain)
    }

    /// Kilometres or miles for every distance, pace and speed in the app.
    private var unitsRow: some View {
        HStack {
            preferenceLabel(icon: "ruler", color: .orange, title: String(localized: "Units"), value: nil)
            Picker("Units", selection: $distanceUnit) {
                Text("Kilometres").tag(DistanceUnit.kilometers)
                Text("Miles").tag(DistanceUnit.miles)
            }
            .pickerStyle(.menu)
            .labelsHidden()
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .onChange(of: distanceUnit) {
            NotificationCenter.default.post(name: .paceOffUnitsChanged, object: nil)
        }
    }

    private var aboutRow: some View {
        preferenceRow(icon: "info.circle",
                      color: .blue,
                      title: String(localized: "About"),
                      value: "v\(appVersion) (\(buildNumber))")
    }

    /// A static (non-tappable) row — same chrome as DisclosureGroup labels.
    private func preferenceRow(icon: String, color: Color, title: String, value: String?) -> some View {
        preferenceLabel(icon: icon, color: color, title: title, value: value)
            .padding(.horizontal, 16)
            .padding(.vertical, 14)
    }

    /// The shared visual treatment for every settings row — icon tile + title + trailing value.
    private func preferenceLabel(icon: String, color: Color, title: String,
                                 value: String?, showsChevron: Bool = false) -> some View {
        HStack(spacing: 14) {
            ZStack {
                RoundedRectangle(cornerRadius: CornerRadius.inset, style: .continuous)
                    .fill(color.opacity(0.18))
                Image(systemName: icon)
                    .scaledFont(size: 14, weight: .semibold)
                    .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                    .foregroundStyle(color)
            }
            .frame(width: 30, height: 30)

            Text(title)
                .font(.system(.body, design: .rounded, weight: .medium))
                .foregroundStyle(.primary)

            Spacer(minLength: 8)

            if let value {
                Text(value)
                    .font(.system(.subheadline, design: .rounded))
                    .foregroundStyle(.secondary)
            }
            if showsChevron {
                Image(systemName: "chevron.right")
                    .font(.system(.caption, weight: .semibold))
                    .foregroundStyle(.tertiary)
            }
        }
    }

    // MARK: - Sign out and delete

    private var deleteDataButton: some View {
        Button(role: .destructive) {
            confirmingDelete = true
        } label: {
            Text("Delete My Data")
                .font(.system(.subheadline, design: .rounded, weight: .medium))
                .frame(maxWidth: .infinity)
        }
        .buttonStyle(.borderless)
        .tint(.red)
        .padding(.bottom, 8)
    }

    private var signOutButton: some View {
        Button(role: .destructive) {
            confirmingSignOut = true
        } label: {
            Label("Sign Out", systemImage: "rectangle.portrait.and.arrow.right")
                .font(.system(.body, design: .rounded, weight: .semibold))
                .frame(maxWidth: .infinity)
                .padding(.vertical, 14)
        }
        .buttonStyle(.bordered)
        .tint(.red)
        .controlSize(.large)
    }

    // MARK: - Helpers

    private func card<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        content()
            .padding(18)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background {
                RoundedRectangle(cornerRadius: CornerRadius.card, style: .continuous)
                    .fill(Color(.secondarySystemGroupedBackground))
                    .shadow(color: .black.opacity(0.05), radius: 8, x: 0, y: 2)
            }
    }

    /// The runner's fastest 1 km, 5 km, 10 km and half, found inside their
    /// runs (`BestEffortService`), each with its date.
    private var bestEffortsCard: some View {
        card {
            VStack(alignment: .leading, spacing: 12) {
                cardLabel("BEST EFFORTS", systemImage: "trophy.fill")
                ForEach(bestEfforts.log.bests, id: \.distance) { effort in
                    HStack(alignment: .firstTextBaseline) {
                        Text(effort.distance.displayName)
                            .font(.system(.body, design: .rounded))
                        Spacer()
                        Text(effort.runStart.formatted(.dateTime.day().month(.abbreviated).year()))
                            .font(.system(.footnote, design: .rounded))
                            .foregroundStyle(.secondary)
                        Text(BestEffortLog.formatTime(effort.seconds))
                            .font(.system(.body, design: .rounded, weight: .semibold))
                            .monospacedDigit()
                    }
                    .accessibilityElement(children: .combine)
                }
                Text("Found inside your runs from their GPS routes, the last 90 days at first.")
                    .font(.system(.caption, design: .rounded))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func cardLabel(_ text: LocalizedStringKey, systemImage: String) -> some View {
        HStack(spacing: 6) {
            Image(systemName: systemImage)
                .font(.system(.caption, weight: .semibold))
                .foregroundStyle(.secondary)
            Text(text)
                .font(.system(.caption, design: .rounded, weight: .semibold))
                .kerning(1.1)
                .foregroundStyle(.secondary)
        }
    }

    /// The time a push really fires, from the planner's own schedule (the
    /// afternoon push goes at half past its hour).
    private func formatTime(of slot: DailyPush.Slot) -> String {
        let schedule = DailyPushPlanner.Schedule(morningHour: morningHour,
                                                 afternoonHour: afternoonHour,
                                                 eveningHour: eveningHour)
        let (hour, minute) = schedule.time(of: slot)
        var components = DateComponents(); components.hour = hour; components.minute = minute
        return Calendar.current.date(from: components)?.formatted(.dateTime.hour().minute())
            ?? String(format: "%d:%02d", hour, minute)
    }

    private var appVersion: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0"
    }
    private var buildNumber: String {
        Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "1"
    }
}

#if DEBUG
#Preview("Profile (signed in)") {
    NavigationStack { ProfileView() }
        .environment(PreviewProfileStore.populated)
        .environment(PreviewAppleSignInService.signedIn)
        .environment(HealthKitService.shared)
        .environment(NotificationScheduler.shared)
        .environment(TrainingPlanStore.shared)
}

#Preview("Profile (empty)") {
    NavigationStack { ProfileView() }
        .environment(PreviewProfileStore.empty)
        .environment(PreviewAppleSignInService.notSignedIn)
        .environment(HealthKitService.shared)
        .environment(NotificationScheduler.shared)
        .environment(TrainingPlanStore.shared)
}
#endif
