// RunDetailView.swift
// Everything Health holds for one run: the GPS route, a summary of every
// recorded figure (time, pace, speed, heart rate, energy, elevation, steps,
// weather), heart rate over time, the elevation profile, per-km splits and
// running dynamics. A figure Health didn't record is left out.

import SwiftUI
import MapKit
import CoreLocation
import Charts

struct RunDetailView: View {
    let run: RunRecord

    /// The runner's unit (kilometres or miles).
    private var units: UnitFormatter { .runner }

    @Environment(\.dynamicTypeSize) private var typeSize

    @State private var routeCoordinates: [CLLocationCoordinate2D] = []
    @State private var isLoadingRoute: Bool = true
    @State private var cameraPosition: MapCameraPosition = .automatic

    /// Per-kilometre splits derived from the route locations + HR samples.
    /// Populated after the route loads; empty for indoor / short runs.
    @State private var splits: [KilometerSplit] = []
    @State private var isLoadingSplits: Bool = true

    /// Heart rate across the run, the elevation along it, and what Health
    /// keeps on the workout itself. Nil until loaded, or when not recorded.
    @State private var heartRate: WorkoutHeartRate?
    @State private var elevation: WorkoutElevation?
    @State private var extras: WorkoutExtras?
    /// This run's fastest 1 km, 5 km, 10 km and half, from its route.
    @State private var efforts: [BestEffort] = []
    /// Time in each heart-rate zone, with the zones it was worked out on.
    @State private var zoneTime: (zones: HeartRateZones, seconds: [TimeInterval])?
    /// "35% of this easy run was in zone 3 or above. …" when it applies.
    @State private var easyNote: String?
    /// The coach's note, nil until the run's data is in, and for a run
    /// whose day the ledger doesn't know.
    @State private var note: CoachNote?

    /// Map height as a fraction of the available screen height. Matches the
    /// proportion used on the Today screen so the experience feels consistent.
    private let mapHeightFraction: CGFloat = 0.42

    var body: some View {
        GeometryReader { geo in
            ScrollView {
                VStack(spacing: 0) {
                    mapSection(height: geo.size.height * mapHeightFraction, topInset: geo.safeAreaInsets.top)

                    VStack(alignment: .leading, spacing: 24) {
                        header
                        if let note {
                            CoachNoteCard(note: note) { keepOriginal(note) }
                        }
                        summaryGrid
                        if let heartRate, heartRate.points.count >= 2 {
                            heartRateCard(heartRate)
                        }
                        if let zoneTime {
                            zonesCard(zoneTime.zones, seconds: zoneTime.seconds)
                        }
                        if let elevation, elevation.high - elevation.low >= 1 {
                            elevationCard(elevation)
                        }
                        splitsSection
                        if !efforts.isEmpty { effortsCard }
                        if hasDynamics { dynamicsSection }
                    }
                    .padding(20)
                    .readableColumn(maxWidth: 900)
                }
            }
            .scrollIndicators(.hidden)
            .ignoresSafeArea(edges: .top)
            .background(Color(.systemGroupedBackground))
        }
        .navigationTitle(run.startDate.formatted(.dateTime.month().day()))
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(.hidden, for: .navigationBar)
        .task(id: run.id) { await loadRouteAndSplits() }
    }

    // MARK: - Map

    /// The route at `height`, or a line on why there's none, which grows
    /// with the text size instead of cutting it off.
    @ViewBuilder
    private func mapSection(height: CGFloat, topInset: CGFloat) -> some View {
        if !routeCoordinates.isEmpty {
            Map(position: $cameraPosition, interactionModes: [.pan, .zoom]) {
                MapPolyline(coordinates: routeCoordinates)
                    .stroke(
                        BrandPalette.track,
                        style: StrokeStyle(lineWidth: 5, lineCap: .round, lineJoin: .round)
                    )
                if let start = routeCoordinates.first {
                    Annotation("Start", coordinate: start) {
                        Circle()
                            .fill(.green)
                            .frame(width: 14, height: 14)
                            .overlay(Circle().stroke(.white, lineWidth: 2))
                    }
                }
                if let end = routeCoordinates.last, routeCoordinates.count > 1 {
                    Annotation("Finish", coordinate: end) {
                        Circle()
                            .fill(.red)
                            .frame(width: 14, height: 14)
                            .overlay(Circle().stroke(.white, lineWidth: 2))
                    }
                }
            }
            .mapStyle(.standard(elevation: .realistic, pointsOfInterest: .excludingAll))
            .frame(height: height)
            .clipped()
        } else {
            VStack(spacing: 10) {
                if isLoadingRoute {
                    ProgressView()
                    Text("Loading route…")
                        .font(.system(.subheadline, design: .rounded))
                        .foregroundStyle(.secondary)
                } else {
                    Image(systemName: "mappin.slash")
                        .scaledFont(size: 36, weight: .light)
                        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                        .foregroundStyle(.secondary)
                    Text("No route recorded")
                        .font(.system(.headline, design: .rounded, weight: .semibold))
                    Text("This run was indoors, on a treadmill, or location wasn't shared.")
                        .font(.system(.subheadline, design: .rounded))
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
            }
            .padding(.horizontal, 24)
            .padding(.top, topInset)
            .padding(.vertical, 16)
            .frame(maxWidth: .infinity, minHeight: height)
            .background(Color(.systemGray6))
        }
    }

    private func loadRouteAndSplits() async {
        if ShotHost.mode != nil { return }
        isLoadingRoute = true
        isLoadingSplits = true
        heartRate = nil
        elevation = nil
        extras = nil
        note = nil
        CoachNarrator.shared.prewarm()
        // Read alongside the route and heart rate, not after them.
        let run = self.run
        let workoutExtras = Task { await HealthKitService.shared.fetchWorkoutExtras(for: run) }

        // Fetch the full CLLocation stream (with timestamps) so we can
        // both draw the map polyline AND compute pace-decay splits from
        // it — one HealthKit round-trip instead of two.
        let locations = await HealthKitService.shared.fetchRunLocations(for: run)
        routeCoordinates = locations.map(\.coordinate)
        isLoadingRoute = false
        efforts = BestEfforts.efforts(
            route: locations.map {
                RoutePoint(time: $0.timestamp, latitude: $0.coordinate.latitude, longitude: $0.coordinate.longitude)
            },
            runStart: run.startDate
        )
        updateCamera(for: routeCoordinates)

        // Splits: convert (date, lat, lon) → cumulative-metres samples
        // and pull HR samples across the workout window.
        let stream = locations.map {
            (date: $0.timestamp,
             lat: $0.coordinate.latitude,
             lon: $0.coordinate.longitude)
        }
        let locationSamples = PaceDecayAnalyser.locationSamples(from: stream)
        let hrRaw = await HealthKitService.shared.fetchHeartRateSamples(
            from: run.startDate, to: run.endDate
        )
        let hrSamples = hrRaw.map {
            PaceDecayAnalyser.HeartRateSample(date: $0.date, bpm: $0.bpm)
        }
        splits = PaceDecayAnalyser().splits(
            locations: locationSamples,
            heartRates: hrSamples,
            splitMeters: units.unit.meters
        )
        isLoadingSplits = false

        heartRate = WorkoutHeartRate(samples: hrRaw, start: run.startDate, end: run.endDate)
        let snapshot = await HealthDataCache.shared.load()
        if let maxHR = HeartRateZones.maxHR(observed: snapshot?.maxHeartRate,
                                            age: snapshot?.userAge ?? HealthKitService.shared.userAge()) {
            let zones = HeartRateZones(maxHR: maxHR)
            let seconds = zones.timeInZones(samples: hrRaw, start: run.startDate, end: run.endDate)
            if seconds.reduce(0, +) > 0 {
                zoneTime = (zones: zones, seconds: seconds)
                let day = await RunLedger.shared.load().day(run.startDate)
                easyNote = EasyRunCheck.note(timeInZones: seconds, meantEasy: EasyRunCheck.isMeantEasy(day))
            }
        }
        // Distances along the whole route; a negative vertical accuracy
        // marks a point without a valid altitude, which the profile skips.
        elevation = WorkoutElevation(samples: zip(locations, locationSamples)
            .filter { $0.0.verticalAccuracy >= 0 }
            .map { (meters: $0.1.cumulativeMeters, altitude: $0.0.altitude) })
        extras = await workoutExtras.value

        guard let plain = await RunReviewService.shared.note(
            for: run,
            measures: RunReviewService.Measures(zoneSeconds: zoneTime?.seconds, splits: splits, efforts: efforts)
        ), !Task.isCancelled else { return }
        note = plain
        if let reworded = await RunReviewService.shared.reworded(plain, for: run), !Task.isCancelled, note == plain {
            note = reworded
        }
    }

    private func keepOriginal(_ shown: CoachNote) {
        let measures = RunReviewService.Measures(zoneSeconds: zoneTime?.seconds, splits: splits, efforts: efforts)
        Task {
            await RunReviewService.shared.keepOriginal(for: run, verdict: shown.verdict)
            note = await RunReviewService.shared.note(for: run, measures: measures)
            NotificationCenter.default.post(name: .paceOffNoteChanged, object: nil)
        }
    }

    private func updateCamera(for coords: [CLLocationCoordinate2D]) {
        guard !coords.isEmpty else { return }
        var minLat = coords[0].latitude, maxLat = coords[0].latitude
        var minLng = coords[0].longitude, maxLng = coords[0].longitude
        for c in coords {
            minLat = min(minLat, c.latitude); maxLat = max(maxLat, c.latitude)
            minLng = min(minLng, c.longitude); maxLng = max(maxLng, c.longitude)
        }
        let center = CLLocationCoordinate2D(
            latitude: (minLat + maxLat) / 2,
            longitude: (minLng + maxLng) / 2
        )
        let span = MKCoordinateSpan(
            latitudeDelta: max((maxLat - minLat) * 1.6, 0.005),
            longitudeDelta: max((maxLng - minLng) * 1.6, 0.005)
        )
        cameraPosition = .region(MKCoordinateRegion(center: center, span: span))
    }

    // MARK: - Header & metrics

    private var header: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(run.startDate.formatted(.dateTime.weekday(.wide).month().day()))
                .font(.system(.headline, design: .rounded))
                .foregroundStyle(.secondary)
            Text(units.distanceTwoDecimals(run.distanceMeters))
                .scaledFont(size: 56, weight: .bold, design: .rounded)
                .lineLimit(1)
                .minimumScaleFactor(0.5)
            Text("\(run.formattedPace(in: units)) · \(run.formattedDuration)")
                .font(.system(.title3, design: .rounded))
                .foregroundStyle(.secondary)
            Text("\(run.startDate.formatted(date: .omitted, time: .shortened))–\(run.endDate.formatted(date: .omitted, time: .shortened))")
                .font(.system(.subheadline, design: .rounded))
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// Two tiles across on iPhone, as many more as fit in a wider window;
    /// one at the accessibility text sizes, so no figure breaks mid-word.
    private var tileColumns: [GridItem] {
        typeSize.isAccessibilitySize ? [GridItem(.flexible())] : [GridItem(.adaptive(minimum: 130), spacing: 12)]
    }

    /// One tile per figure Health recorded for this run, in a fixed order.
    private var summaryGrid: some View {
        LazyVGrid(columns: tileColumns, spacing: 12) {
            ForEach(summaryItems) { item in
                metric(item.label, value: item.value, icon: item.icon)
            }
        }
    }

    private struct SummaryItem: Identifiable {
        let label: LocalizedStringKey
        let value: String
        let icon: String
        /// Every tile has its own symbol.
        var id: String { icon }
    }

    private var summaryItems: [SummaryItem] {
        var items = [SummaryItem(label: "DURATION", value: run.formattedDuration, icon: "stopwatch")]
        if run.distanceMeters > 0 {
            items.append(SummaryItem(label: "AVG PACE", value: run.formattedPace(in: units), icon: "speedometer"))
        }
        if run.distanceMeters > 0, run.durationSeconds > 0 {
            let speed = units.speed(metersPerSecond: run.distanceMeters / run.durationSeconds)
            items.append(SummaryItem(label: "AVG SPEED", value: speed, icon: "gauge.with.dots.needle.33percent"))
        }
        if let avg = run.averageHeartRate ?? heartRate?.average {
            items.append(SummaryItem(label: "AVG HEART RATE", value: "\(Int(avg.rounded())) bpm", icon: "heart.fill"))
        }
        if let heartRate {
            items.append(SummaryItem(label: "MAX HEART RATE", value: "\(Int(heartRate.high.rounded())) bpm", icon: "arrow.up.heart.fill"))
            items.append(SummaryItem(label: "MIN HEART RATE", value: "\(Int(heartRate.low.rounded())) bpm", icon: "arrow.down.heart.fill"))
        }
        if let kcal = run.activeEnergyKcal {
            items.append(SummaryItem(label: "ACTIVE ENERGY", value: "\(Int(kcal.rounded())) kcal", icon: "flame.fill"))
        }
        // Gain and loss from one source: Health's own figures when it has
        // them, else the route's. Indoors there's no elevation to speak of.
        if extras?.indoor != true {
            let fromHealth = extras?.elevationGainMeters != nil
            let gain = fromHealth ? extras?.elevationGainMeters : elevation?.gain
            let loss = fromHealth ? extras?.elevationLossMeters : elevation?.loss
            if let gain {
                items.append(SummaryItem(label: "ELEVATION GAIN", value: units.elevation(gain), icon: "arrow.up.right"))
            }
            if let loss {
                items.append(SummaryItem(label: "ELEVATION LOSS", value: units.elevation(loss), icon: "arrow.down.right"))
            }
        }
        if let steps = extras?.steps {
            items.append(SummaryItem(label: "STEPS", value: Int(steps.rounded()).formatted(), icon: "shoeprints.fill"))
        }
        if let temperature = extras?.temperatureCelsius {
            let humidity = extras?.humidityPercent.map { " · \(Int($0.rounded()))%" } ?? ""
            items.append(SummaryItem(label: "WEATHER", value: "\(WeatherFormat.runner.degrees(temperature))\(humidity)", icon: "thermometer.medium"))
        }
        if let indoor = extras?.indoor {
            items.append(SummaryItem(label: "LOCATION", value: indoor ? String(localized: "Indoor") : String(localized: "Outdoor"), icon: indoor ? "house.fill" : "tree.fill"))
        }
        if let mets = extras?.averageMETs {
            items.append(SummaryItem(label: "INTENSITY", value: String(localized: "\(mets.formatted(.number.precision(.fractionLength(1)))) METs"), icon: "bolt.heart.fill"))
        }
        return items
    }

    // MARK: - Heart rate over time

    private func heartRateCard(_ heartRate: WorkoutHeartRate) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            sectionLabel("HEART RATE")
            Text("\(Int(heartRate.low.rounded()))–\(Int(heartRate.high.rounded())) bpm, \(Int(heartRate.average.rounded())) on average")
                .font(.system(.subheadline, design: .rounded, weight: .medium))
            Chart {
                ForEach(heartRate.points) { point in
                    LineMark(
                        x: .value("Time", point.date),
                        y: .value("bpm", point.bpm)
                    )
                    .interpolationMethod(.monotone)
                    .foregroundStyle(Color.pink)
                }
                RuleMark(y: .value("Average", heartRate.average))
                    .foregroundStyle(Color.secondary)
                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 4]))
            }
            .chartYScale(domain: max(0, heartRate.low - 10)...(heartRate.high + 10))
            .chartXAxis {
                AxisMarks(values: .automatic(desiredCount: 5)) { _ in
                    AxisGridLine()
                    AxisValueLabel(format: Date.FormatStyle.dateTime.hour().minute())
                }
            }
            .chartYAxis {
                AxisMarks(position: .leading)
            }
            .frame(height: 180)
        }
        .padding(16)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: CornerRadius.card, style: .continuous))
    }

    // MARK: - Heart-rate zones

    /// Time in each zone as one bar, a row per zone, and the easy-run note
    /// when a run meant to be easy wasn't.
    private func zonesCard(_ zones: HeartRateZones, seconds: [TimeInterval]) -> some View {
        let total = max(seconds.reduce(0, +), 1)
        return VStack(alignment: .leading, spacing: 12) {
            sectionLabel("HEART RATE ZONES")
            GeometryReader { geo in
                HStack(spacing: 2) {
                    ForEach(0..<5, id: \.self) { i in
                        if seconds[i] > 0 {
                            Rectangle()
                                .fill(Self.zoneColor(i + 1))
                                .frame(width: max(2, (geo.size.width - 8) * seconds[i] / total))
                        }
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: CornerRadius.bar, style: .continuous))
            }
            .frame(height: 14)
            .accessibilityHidden(true)
            VStack(spacing: 6) {
                ForEach((0..<5).reversed(), id: \.self) { i in
                    let range = zones.range(of: i + 1)
                    HStack(spacing: 8) {
                        Circle().fill(Self.zoneColor(i + 1)).frame(width: 8, height: 8)
                            .accessibilityHidden(true)
                        Text("Zone \(i + 1)")
                            .font(.system(.subheadline, design: .rounded, weight: .medium))
                        Text(i == 0 ? "under \(Int(range.upperBound.rounded())) bpm"
                                    : "\(Int(range.lowerBound.rounded()))–\(Int(range.upperBound.rounded())) bpm")
                            .font(.system(.footnote, design: .rounded))
                            .foregroundStyle(.secondary)
                        Spacer()
                        Text(Self.minutesText(seconds[i]))
                            .font(.system(.subheadline, design: .rounded, weight: .semibold))
                            .monospacedDigit()
                    }
                    .accessibilityElement(children: .combine)
                }
            }
            if let easyNote {
                Label(easyNote, systemImage: "tortoise.fill")
                    .font(.system(.footnote, design: .rounded, weight: .medium))
                    .foregroundStyle(BrandPalette.trackText)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Text("Zones from a max heart rate of \(Int(zones.maxHR.rounded())) bpm.")
                .font(.system(.caption, design: .rounded))
                .foregroundStyle(.secondary)
        }
        .padding(16)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: CornerRadius.card, style: .continuous))
    }

    static func zoneColor(_ zone: Int) -> Color {
        switch zone {
        case 1: return .gray
        case 2: return .blue
        case 3: return .green
        case 4: return .orange
        default: return .red
        }
    }

    /// "24 min", "1 h 05 min", "<1 min".
    static func minutesText(_ seconds: TimeInterval) -> String {
        let minutes = Int((seconds / 60).rounded())
        if seconds > 0 && minutes == 0 { return String(localized: "<1 min") }
        return minutes >= 60
            ? String(localized: "\(minutes / 60) h \(String(format: "%02d", minutes % 60)) min")
            : String(localized: "\(minutes) min")
    }

    // MARK: - Elevation profile

    private func elevationCard(_ elevation: WorkoutElevation) -> some View {
        let low = units.elevationValue(elevation.low)
        let high = units.elevationValue(elevation.high)
        let room = units.elevationValue(5)
        return VStack(alignment: .leading, spacing: 12) {
            sectionLabel("ELEVATION")
            Text("\(Int(low.rounded()))–\(Int(high.rounded())) \(units.elevationSymbol) above sea level")
                .font(.system(.subheadline, design: .rounded, weight: .medium))
            Chart {
                ForEach(elevation.points) { point in
                    AreaMark(
                        x: .value(units.unit.symbol, units.value(point.meters)),
                        yStart: .value("Base", low - room),
                        yEnd: .value(units.elevationSymbol, units.elevationValue(point.altitude))
                    )
                    .interpolationMethod(.monotone)
                    .foregroundStyle(BrandPalette.trackFill.opacity(0.35))
                    LineMark(
                        x: .value(units.unit.symbol, units.value(point.meters)),
                        y: .value(units.elevationSymbol, units.elevationValue(point.altitude))
                    )
                    .interpolationMethod(.monotone)
                    .foregroundStyle(BrandPalette.track)
                }
            }
            .chartYScale(domain: (low - room)...(high + room))
            .chartXAxis {
                AxisMarks(values: .automatic(desiredCount: 5)) { value in
                    AxisGridLine()
                    AxisValueLabel {
                        if let distance = value.as(Double.self) {
                            Text(units.distance(distance * units.unit.meters))
                                .font(.system(.caption2, design: .rounded))
                        }
                    }
                }
            }
            .chartYAxis {
                AxisMarks(position: .leading)
            }
            .frame(height: 150)
        }
        .padding(16)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: CornerRadius.card, style: .continuous))
    }

    // MARK: - Pace-decay chart

    /// Nothing to render when the run had no route (indoor, permission
    /// denied) or was shorter than two splits. Otherwise: bar chart of the
    /// pace per km (or mile) + a HR line overlay when we have HR data, and a
    /// headline naming any big shift ("Slowed 22 s/km in the final third").
    @ViewBuilder
    private var splitsSection: some View {
        if isLoadingSplits {
            splitsLoading
        } else if splits.count >= 2 {
            splitsCard
        } else {
            EmptyView()
        }
    }

    /// "BEST EFFORTS": each distance this run covered, its time, and "Best"
    /// where it's the runner's fastest so far.
    private var effortsCard: some View {
        let bests = BestEffortService.shared.log
        return VStack(alignment: .leading, spacing: 10) {
            sectionLabel("BEST EFFORTS")
            ForEach(efforts, id: \.distance) { effort in
                HStack {
                    Text(effort.distance.displayName)
                        .font(.system(.subheadline, design: .rounded))
                    Spacer()
                    if bests.best(effort.distance) == effort {
                        Text("Best")
                            .font(.system(.caption, design: .rounded, weight: .bold))
                            .foregroundStyle(BrandPalette.trackText)
                    }
                    Text(BestEffortLog.formatTime(effort.seconds))
                        .font(.system(.subheadline, design: .rounded, weight: .semibold))
                        .monospacedDigit()
                }
                .accessibilityElement(children: .combine)
            }
        }
        .padding(16)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: CornerRadius.card, style: .continuous))
    }

    private var splitsLoading: some View {
        VStack(alignment: .leading, spacing: 12) {
            sectionLabel(splitsLabel)
            HStack {
                ProgressView()
                Text("Computing splits…")
                    .font(.system(.subheadline, design: .rounded))
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .center)
            .padding(.vertical, 24)
        }
        .padding(16)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: CornerRadius.card, style: .continuous))
    }

    private var splitsCard: some View {
        // Pace domain: pad by 15 s each side so the tallest bar isn't jammed
        // against the axis. Bigger sec/km (slower) sits UP on the axis by
        // default — the intuitive read is "taller = slower".
        let minPace = (splits.map(\.secondsPerKm).min() ?? 0) - 15
        let maxPace = (splits.map(\.secondsPerKm).max() ?? 0) + 15
        let hasHR = splits.contains { $0.averageHeartRate != nil }
        let labelled = labelledSplits

        return VStack(alignment: .leading, spacing: 12) {
            sectionLabel(splitsLabel)
            if let headline = PaceDecayAnalyser.headline(splits, units: units) {
                Text(headline)
                    .font(.system(.subheadline, design: .rounded, weight: .medium))
                    .foregroundStyle(.primary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Chart {
                ForEach(splits) { split in
                    BarMark(
                        x: .value("Km", split.index),
                        yStart: .value("Base", minPace),
                        yEnd: .value("sec/km", split.secondsPerKm)
                    )
                    .foregroundStyle(BrandPalette.trackFill)
                    .cornerRadius(CornerRadius.bar)
                    .annotation(position: .top, alignment: .center) {
                        if labelled.contains(split.index) {
                            Text(units.paceNumber(secondsPerKm: split.secondsPerKm))
                                .font(.system(.caption2, design: .rounded, weight: .semibold))
                                .foregroundStyle(.secondary)
                                .fixedSize()
                        }
                    }
                }
            }
            .chartYScale(domain: minPace...maxPace)
            .chartYAxis {
                AxisMarks(position: .leading, values: .automatic(desiredCount: 4)) { value in
                    AxisGridLine()
                    AxisValueLabel {
                        if let sec = value.as(Double.self) {
                            Text(units.paceNumber(secondsPerKm: sec))
                                .font(.system(.caption2, design: .rounded))
                        }
                    }
                }
            }
            .chartXAxis {
                AxisMarks(values: .automatic(desiredCount: min(splits.count, 8))) { value in
                    AxisGridLine()
                    AxisValueLabel {
                        if let km = value.as(Int.self) {
                            Text("\(km)")
                                .font(.system(.caption2, design: .rounded))
                        }
                    }
                }
            }
            .frame(height: 200)

            splitsTable(showsHR: hasHR)
        }
        .padding(16)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: CornerRadius.card, style: .continuous))
    }

    /// The bars that carry their pace: all of them while there's room, else
    /// the fastest and the slowest. The table below has every one.
    private var labelledSplits: Set<Int> {
        guard splits.count > 8 || typeSize.isAccessibilitySize else { return Set(splits.map(\.index)) }
        let ends = [splits.min { $0.secondsPerKm < $1.secondsPerKm }, splits.max { $0.secondsPerKm < $1.secondsPerKm }]
        return Set(ends.compactMap { $0?.index })
    }

    /// One row per km (or mile): its pace, its average heart rate (when recorded,
    /// red above the run's median) and the elapsed time at its end.
    private func splitsTable(showsHR: Bool) -> some View {
        VStack(spacing: 0) {
            SplitRow(km: units.unit.symbol.uppercased(), pace: String(localized: "PACE"),
                     hr: showsHR ? String(localized: "HR") : nil, time: String(localized: "TIME"), isHeader: true)
            ForEach(splits) { split in
                Divider()
                SplitRow(
                    km: "\(split.index)",
                    pace: units.paceNumber(secondsPerKm: split.secondsPerKm),
                    hr: showsHR ? (split.averageHeartRate.map { "\(Int($0.rounded()))" } ?? "--") : nil,
                    hrColor: hrColor(for: split.averageHeartRate),
                    time: formatElapsed(split.cumulativeSeconds),
                    isHeader: false
                )
            }
        }
        // Four columns of figures fit no further than this.
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
    }

    /// "27:41", or "1:02:05" past the hour.
    private func formatElapsed(_ seconds: Double) -> String {
        let total = Int(seconds.rounded())
        let h = total / 3600, m = (total % 3600) / 60, s = total % 60
        return h > 0 ? String(format: "%d:%02d:%02d", h, m, s) : String(format: "%d:%02d", m, s)
    }

    /// Redden HR values that sit above the run's own median — a cheap way
    /// to flag effort spikes without needing a personal max HR baseline.
    private func hrColor(for bpm: Double?) -> Color {
        guard let bpm else { return .secondary }
        let hrValues = splits.compactMap(\.averageHeartRate).sorted()
        guard !hrValues.isEmpty else { return .primary }
        let median = hrValues[hrValues.count / 2]
        return bpm > median + 5 ? BrandPalette.stopText : .primary
    }

    /// "PACE PER KM", "PACE PER MILE".
    private var splitsLabel: LocalizedStringKey {
        units.unit == .miles ? "PACE PER MILE" : "PACE PER KM"
    }

    private func sectionLabel(_ text: LocalizedStringKey) -> some View {
        Text(text)
            .font(.system(.caption, design: .rounded, weight: .semibold))
            .kerning(1.2)
            .foregroundStyle(.secondary)
    }

    private var hasDynamics: Bool {
        run.averagePowerWatts != nil
            || run.averageStrideLengthMeters != nil
            || run.averageVerticalOscillationCm != nil
            || run.averageGroundContactMs != nil
            || run.averageCadenceSpm != nil
    }

    private var dynamicsSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("RUNNING DYNAMICS")
                .font(.system(.caption, design: .rounded, weight: .semibold))
                .kerning(1.2)
                .foregroundStyle(.secondary)
            LazyVGrid(columns: tileColumns, spacing: 12) {
                if let p = run.averagePowerWatts {
                    metric("POWER", value: "\(Int(p)) W", icon: "bolt.fill")
                }
                if let s = run.averageStrideLengthMeters {
                    metric("STRIDE", value: "\(s.formatted(.number.precision(.fractionLength(2)))) m", icon: "ruler")
                }
                if let v = run.averageVerticalOscillationCm {
                    metric("VERTICAL OSC.", value: "\(v.formatted(.number.precision(.fractionLength(1)))) cm", icon: "arrow.up.and.down")
                }
                if let g = run.averageGroundContactMs {
                    metric("GROUND CONTACT", value: "\(Int(g)) ms", icon: "shoe")
                }
                if let c = run.averageCadenceSpm {
                    metric("CADENCE", value: "\(Int(c)) spm", icon: "metronome")
                }
            }
        }
    }

    private func metric(_ label: LocalizedStringKey, value: String, icon: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Image(systemName: icon)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Text(label)
                    .font(.system(.caption2, design: .rounded, weight: .semibold))
                    .kerning(0.8)
                    .foregroundStyle(.secondary)
            }
            Text(value)
                .font(.system(.title3, design: .rounded, weight: .semibold))
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: CornerRadius.control, style: .continuous))
    }
}

/// One line of the splits table. Its columns grow with the text.
private struct SplitRow: View {
    let km: String
    let pace: String
    let hr: String?
    var hrColor: Color = .secondary
    let time: String
    let isHeader: Bool

    @ScaledMetric(relativeTo: .subheadline) private var kmWidth: CGFloat = 36
    @ScaledMetric(relativeTo: .subheadline) private var hrWidth: CGFloat = 56
    @ScaledMetric(relativeTo: .subheadline) private var timeWidth: CGFloat = 64

    var body: some View {
        HStack {
            Text(km).frame(width: kmWidth, alignment: .leading)
            Text(pace).frame(maxWidth: .infinity, alignment: .leading)
            if let hr {
                Text(hr)
                    .foregroundStyle(isHeader ? Color.secondary : hrColor)
                    .frame(width: hrWidth, alignment: .trailing)
            }
            Text(time).frame(width: timeWidth, alignment: .trailing)
        }
        .lineLimit(1)
        .minimumScaleFactor(0.7)
        .font(isHeader
              ? Font.system(.caption2, design: .rounded, weight: .semibold)
              : Font.system(.subheadline, design: .rounded, weight: .medium))
        .foregroundStyle(isHeader ? Color.secondary : Color.primary)
        .monospacedDigit()
        .padding(.vertical, 6)
        .accessibilityElement(children: .combine)
    }
}

#if DEBUG
private let sampleSplits: [KilometerSplit] = [
    KilometerSplit(index: 1, secondsPerKm: 335, averageHeartRate: 150, cumulativeSeconds: 335),
    KilometerSplit(index: 2, secondsPerKm: 328, averageHeartRate: 154, cumulativeSeconds: 663),
    KilometerSplit(index: 3, secondsPerKm: 330, averageHeartRate: 157, cumulativeSeconds: 993),
    KilometerSplit(index: 4, secondsPerKm: 344, averageHeartRate: 163, cumulativeSeconds: 1_337),
    KilometerSplit(index: 5, secondsPerKm: 352, averageHeartRate: 168, cumulativeSeconds: 1_689),
    KilometerSplit(index: 6, secondsPerKm: 358, averageHeartRate: 171, cumulativeSeconds: 2_047),
    KilometerSplit(index: 7, secondsPerKm: 363, averageHeartRate: 172, cumulativeSeconds: 2_410),
    KilometerSplit(index: 8, secondsPerKm: 349, averageHeartRate: 168, cumulativeSeconds: 2_759),
]

/// Wrapper used only in previews so we can seed the split state without
/// touching HealthKit. Keeps the production `RunDetailView` init clean.
private struct PaceDecayPreviewHost: View {
    let run: RunRecord
    let splits: [KilometerSplit]
    var body: some View {
        NavigationStack {
            RunDetailView.previewWithSplits(run: run, splits: splits)
        }
    }
}

extension RunDetailView {
    /// Build a preview-only variant that pre-populates the splits state.
    /// Kept behind an extension so the production initializer stays a
    /// simple `RunDetailView(run:)`.
    fileprivate static func previewWithSplits(run: RunRecord, splits: [KilometerSplit]) -> some View {
        var view = RunDetailView(run: run)
        view._note = State(initialValue: .sampleReworded)
        view._splits = State(initialValue: splits)
        view._isLoadingSplits = State(initialValue: false)
        view._isLoadingRoute = State(initialValue: false)
        return view
    }
}

#Preview("Run detail") {
    NavigationStack {
        RunDetailView(run: .sample)
    }
}

#Preview("Run detail — with pace decay") {
    PaceDecayPreviewHost(run: .sample, splits: sampleSplits)
}
#endif

extension RunDetailView {
    /// TEMPORARY: a half marathon with its splits and zones.
    static var shot: some View {
        var view = RunDetailView(run: .sample)
        var total = 0.0
        view._splits = State(initialValue: (1...21).map { i in
            let pace = 330 + Double(i % 5) * 7 + Double(i)
            total += pace
            return KilometerSplit(index: i, secondsPerKm: pace, averageHeartRate: 148 + Double(i), cumulativeSeconds: total)
        })
        view._note = State(initialValue: .sample)
        view._zoneTime = State(initialValue: (zones: HeartRateZones(maxHR: 188), seconds: [240, 1_500, 700, 250, 32]))
        view._isLoadingSplits = State(initialValue: false)
        view._isLoadingRoute = State(initialValue: false)
        return view
    }
}
