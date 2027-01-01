// TrainingPlanSettingsView.swift
// Mini settings sheet for the currently-active training plan. Lets the user
// see the long-run day, the Pace Score used, and end the plan. To switch tier or
// long-run day mid-plan, end this plan and pick a new one — that's simpler
// than partial regeneration and avoids surprising progress loss.

import SwiftUI

struct TrainingPlanSettingsView: View {

    @Environment(TrainingPlanStore.self) private var planStore
    @Environment(TodayViewModel.self) private var todayVM: TodayViewModel?
    @Environment(\.dismiss) private var dismiss

    @State private var confirmingEnd = false

    var body: some View {
        NavigationStack {
            Form {
                if let plan = planStore.activePlan {
                    Section("Active plan") {
                        LabeledContent("Name", value: plan.displayName)
                        LabeledContent("Weeks", value: "\(plan.weekCount)")
                        if plan.runWalk != nil {
                            LabeledContent("Run days", value: RunWalkPlanner.sessionDaysText(anchor: plan.longRunDay))
                        } else {
                            LabeledContent("Long-run day", value: plan.longRunDay.displayName)
                            LabeledContent("Cross training", value: plan.crossTraining?.displayName ?? String(localized: "None"))
                            LabeledContent("Pace Score", value: String(format: "%.0f", plan.vdot))
                        }
                        LabeledContent(
                            plan.startsLater() ? "Starts" : "Started",
                            value: plan.firstDay.formatted(.dateTime.month().day().year())
                        )
                    }

                    Section {
                        Button(role: .destructive) {
                            confirmingEnd = true
                        } label: {
                            Label("End this plan", systemImage: "stop.circle")
                        }
                    } footer: {
                        Text(plan.runWalk != nil
                             ? "To change the run days, end this plan and pick it again. Your run history is untouched."
                             : "To change the long-run day, intensity or cross training, end this plan and pick a new one. Your run history is untouched.")
                    }
                } else {
                    Text("No active plan.")
                        .foregroundStyle(.secondary)
                }
            }
            .navigationTitle("Plan Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
            .confirmationDialog("End this training plan?",
                                isPresented: $confirmingEnd,
                                titleVisibility: .visible) {
                Button("End Plan", role: .destructive) {
                    planStore.clear()
                    if let todayVM { Task { await todayVM.planChanged() } }
                    dismiss()
                }
                Button("Cancel", role: .cancel) {}
            }
        }
    }
}

#if DEBUG
#Preview("Plan settings — active") {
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
    return TrainingPlanSettingsView()
        .environment(store)
}
#endif
