// DayReasonsView.swift
// "Why this today": what moved today's prescription, strongest first, and
// where it starts from (`DayReasoning`). Opened from Today's hero.

import SwiftUI

struct DayReasonsView: View {
    let reasons: [DayReason]
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List(reasons) { reason in
                Label {
                    Text(reason.text)
                        .font(.system(.body, design: .rounded, weight: reason.isChange ? .semibold : .regular))
                } icon: {
                    Image(systemName: reason.kind.symbol)
                        .foregroundStyle(reason.isChange ? BrandPalette.trackText : BrandPalette.fitness)
                }
                .padding(.vertical, 4)
            }
            .navigationTitle("Why this today")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }
}

private extension DayReason.Kind {
    var symbol: String {
        switch self {
        case .unwell: "bed.double.fill"
        case .minimum: "timer"
        case .trainingBreak: "calendar"
        case .readiness, .restingHR: "heart.fill"
        case .longRunYesterday: "figure.run"
        case .cap: "ruler"
        case .heat: "thermometer.sun"
        case .push: "arrow.up.right"
        case .source: "list.bullet.rectangle.portrait"
        case .recovered: "checkmark.circle.fill"
        }
    }
}

#if DEBUG
#Preview("Why this today") {
    DayReasonsView(reasons: TodayViewModel.preview(readiness: .sampleRed).reasons)
}
#endif
