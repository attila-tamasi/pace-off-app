// CoachNoteCard.swift
// The coach's note on a run: the verdict, what happened, one tip. When
// Apple Intelligence wrote the words, the card says so and offers the
// original back.

import SwiftUI

struct CoachNoteCard: View {
    let note: CoachNote
    /// Puts Runlark's own words back.
    var onKeepOriginal: () -> Void = {}

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 8) {
                Label(note.headline, systemImage: note.verdict.symbol)
                    .font(.system(.title3, design: .rounded, weight: .bold))
                    .foregroundStyle(note.verdict.color)
                Text(note.body)
                    .font(.system(.body, design: .rounded))
                Text(note.tip)
                    .font(.system(.body, design: .rounded, weight: .semibold))
            }
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityElement(children: .combine)

            if note.isReworded {
                VStack(alignment: .leading, spacing: 6) {
                    Label("Written by Apple Intelligence", systemImage: "sparkles")
                        .font(.system(.footnote, design: .rounded))
                        .foregroundStyle(.secondary)
                    Button("Use the original wording", action: onKeepOriginal)
                        .font(.system(.footnote, design: .rounded, weight: .semibold))
                        .buttonStyle(.bordered)
                }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: CornerRadius.card, style: .continuous))
    }
}

extension RunVerdict {
    var symbol: String {
        switch self {
        case .onPlan: "checkmark.circle.fill"
        case .tooFast: "hare.fill"
        case .tooSlow: "tortoise.fill"
        case .cutShort: "circle.bottomhalf.filled"
        case .wentLong: "arrow.right.to.line"
        case .easyTooHard: "heart.fill"
        case .unplanned: "plus.circle.fill"
        }
    }

    var color: Color {
        switch self {
        case .onPlan: BrandPalette.goodText
        case .unplanned: BrandPalette.fitness
        default: BrandPalette.cautionText
        }
    }
}

#if DEBUG
#Preview("Coach's note") {
    ScrollView {
        VStack {
            CoachNoteCard(note: .sample)
            CoachNoteCard(note: .sampleReworded)
        }
        .padding()
    }
    .background(Color(.systemGroupedBackground))
}
#endif
