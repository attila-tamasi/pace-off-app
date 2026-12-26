// PadRunsView.swift
// Every run Health holds beside the one that's open. By date they're under
// their month with its distance; longest and fastest first are plain lists.
// In a narrow window the two columns become one, as split views do.

import SwiftUI

struct PadRunsView: View {

    @Environment(StatisticsStore.self) private var store
    @Environment(\.horizontalSizeClass) private var sizeClass

    @AppStorage(AppGroup.Keys.distanceUnit, store: AppGroup.sharedDefaults)
    private var distanceUnit: DistanceUnit = .default(for: .current)
    @SceneStorage("pad.runs.order") private var order: RunListOrder = .newest

    @State private var selection: RunRecord.ID?

    private var units: UnitFormatter { UnitFormatter(unit: distanceUnit) }

    var body: some View {
        if store.runs.isEmpty {
            if store.hasLoaded {
                NoRunsView()
            } else {
                ProgressView("Reading your runs…")
            }
        } else {
            NavigationSplitView {
                list
                    .navigationTitle("Runs")
                    .navigationSplitViewColumnWidth(min: 280, ideal: 340, max: 420)
                    .toolbar(removing: .sidebarToggle)
                    .toolbar {
                        ToolbarItem(placement: .topBarTrailing) { orderMenu }
                    }
            } detail: {
                if let run = store.runs.first(where: { $0.id == selection }) {
                    // Its own identity, so nothing of the last run lingers
                    // while this one loads.
                    NavigationStack { RunDetailView(run: run) }.id(run.id)
                } else {
                    ContentUnavailableView("Select a run", systemImage: "figure.run",
                                           description: Text("Its route, splits and heart rate show here."))
                }
            }
            .navigationSplitViewStyle(.balanced)
            .onAppear(perform: selectFirst)
        }
    }

    /// Beside the list, an empty pane helps nobody: open the newest run. In
    /// one column that would skip the list, so there it waits for a tap.
    private func selectFirst() {
        if selection == nil, sizeClass == .regular { selection = order.sorted(store.runs).first?.id }
    }

    private var list: some View {
        List(selection: $selection) {
            if order == .newest {
                ForEach(RunMonth.months(store.runs)) { month in
                    Section {
                        ForEach(month.runs) { row($0) }
                    } header: {
                        HStack {
                            Text(month.start.formatted(.dateTime.month(.wide).year()))
                            Spacer()
                            Text(units.distanceOneDecimal(month.meters))
                        }
                        .accessibilityElement(children: .combine)
                    }
                }
            } else {
                ForEach(order.sorted(store.runs)) { row($0) }
            }
        }
        .refreshable { await store.refresh() }
    }

    /// Its own colours: a selected sidebar row tints the text, and the small
    /// line turns too pale to read on the selection.
    private func row(_ run: RunRecord) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(units.distanceTwoDecimals(run.distanceMeters))
                .font(.headline)
            Text(run.startDate.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated).year()))
                .font(.subheadline)
            Text(details(run))
                .font(.footnote)
                .foregroundStyle(run.id == selection ? Color(.label) : Color(.secondaryLabel))
        }
        .foregroundStyle(Color(.label))
        .accessibilityElement(children: .combine)
    }

    /// "5:32/km · 45:22 · 154 bpm".
    private func details(_ run: RunRecord) -> String {
        var parts = [run.formattedPace(in: units), run.formattedDuration]
        if let bpm = run.averageHeartRate { parts.append("\(Int(bpm.rounded())) bpm") }
        return parts.joined(separator: " · ")
    }

    private var orderMenu: some View {
        Menu {
            Picker("Sort by", selection: $order) {
                Text("Newest First").tag(RunListOrder.newest)
                Text("Longest First").tag(RunListOrder.longest)
                Text("Fastest First").tag(RunListOrder.fastest)
            }
        } label: {
            Label("Sort", systemImage: "arrow.up.arrow.down")
        }
    }
}

#if DEBUG
#Preview("Runs") {
    PadRunsView()
        .environment(StatisticsStore.preview)
}
#endif
