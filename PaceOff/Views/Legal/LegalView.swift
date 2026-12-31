// LegalView.swift
// Enum-driven scrollable long-form legal screens. The terms and the
// privacy policy say the same as the public pages, nextcute.com/pace-off/
// (`public/pace-off/` in the nextcute-website repository): change them together.

import SwiftUI

enum LegalDocument: String, Identifiable, CaseIterable {
    case terms
    case privacy
    case eula

    var id: String { rawValue }

    var title: String {
        switch self {
        case .terms:   return String(localized: "Terms of Service")
        case .privacy: return String(localized: "Privacy Policy")
        case .eula:    return String(localized: "End User License Agreement")
        }
    }

    var shortLabel: String {
        switch self {
        case .terms:   return String(localized: "Terms")
        case .privacy: return String(localized: "Privacy")
        case .eula:    return String(localized: "EULA")
        }
    }
}

struct LegalView: View {
    let document: LegalDocument
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Text(document.title)
                        .font(.system(.largeTitle, design: .rounded, weight: .bold))

                    Text("Last updated: \(Self.lastUpdated)")
                        .font(.system(.footnote, design: .rounded))
                        .foregroundStyle(.secondary)

                    Divider().padding(.vertical, 4)

                    body(for: document)
                }
                .padding(20)
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle(document.shortLabel)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }

    @ViewBuilder
    private func body(for document: LegalDocument) -> some View {
        switch document {
        case .terms:   termsBody
        case .privacy: privacyBody
        case .eula:    eulaBody
        }
    }

    // MARK: - Terms

    private var termsBody: some View {
        VStack(alignment: .leading, spacing: 14) {
            section("1. The agreement",
                    "By using Pace Off (\"the App\") you agree to these terms. If you do not agree, do not use the App.")
            section("2. What the App does",
                    "Pace Off reads your running, heart and sleep data from Apple Health on your device. From it the App suggests runs and training plans, estimates fitness and race times, and schedules local notifications. The estimates can be wrong.")
            section("3. Not medical advice",
                    "Pace Off gives general training suggestions. It is not a medical device, does not diagnose or treat any condition, and does not replace a doctor. Talk to a doctor before you start a training program, and if you have a health condition or symptoms.")
            section("4. Your responsibility",
                    "Running carries a risk of injury. You decide whether a suggested run is right for you. Stop if you feel pain, dizziness or distress. Mind the traffic, the weather and your surroundings.")
            section("5. Accounts",
                    "Pace Off works without an account. If you choose Sign in with Apple, the App keeps the identifier on this device only. Pace Off has no server.")
            section("6. Availability",
                    "The App is provided as it is. It depends on Apple Health, Apple Weather and other Apple services, which can change or be unavailable. We may change or end features.")
            section("7. Liability",
                    "As far as the law allows, we are not liable for indirect or consequential damages from using the App. Nothing in these terms limits liability that cannot be limited by law, or your rights as a consumer.")
            section("8. Changes",
                    "When these terms change, the new version appears here with a new date.")
            section("9. Contact",
                    "Questions? Write to [info@nextcute.com](mailto:info@nextcute.com).")
        }
    }

    // MARK: - Privacy

    private var privacyBody: some View {
        VStack(alignment: .leading, spacing: 14) {
            section("Short version",
                    "We do not collect your data. Pace Off has no server, no analytics and no ads. Your data stays on your devices. One exception is yours to turn on: weather-aware advice sends your approximate location to Apple Weather, never to us.")
            section("What we read from Apple Health",
                    "With your permission: workouts and their routes, heart rate, resting heart rate, heart rate variability, VO₂ max, distance, steps, active energy, running dynamics, sleep, date of birth and sex. The App uses them only to work out and show your training, on your device. We never use them for advertising and never sell or share them.")
            section("What we write to Apple Health",
                    "Runs you record with Pace Off on Apple Watch are saved to Apple Health with their routes.")
            section("What the App keeps on your devices",
                    "Your profile (name, optional birthday, goal, personal best and photo), your settings, your training plan, a copy of the latest Health readings, and a log of what each day asked for and how your runs went. The iPhone sends the day's run to your Apple Watch. Your device backup may include this data.")
            section("Sign in with Apple",
                    "Optional. If you use it, the App keeps Apple's identifier for you, and your name if you share it, on this device.")
            section("Weather",
                    "Off until you turn it on in Profile. While it is on, the App sends your approximate location to Apple Weather to get the forecast, and keeps the last location and forecast on your device. Turning it off deletes both.")
            section("Apple Intelligence",
                    "On supported iPhones, Apple's on-device model may reword some of the App's texts. This happens on your iPhone.")
            section("Notifications",
                    "The App schedules its notifications on your device. It does not use remote push.")
            section("If you write to us",
                    "We use your address and your message only to answer you, and delete them once the matter is closed and no law requires us to keep them.")
            section("Children",
                    "The App is not directed at children under 13.")
            section("Your controls",
                    "Delete My Data in Profile erases what the App keeps on the iPhone. You can turn off Health access in the Health app and location in Settings, and deleting the App removes its data. Runs saved to Apple Health stay there until you delete them in Health.")
            section("Changes and contact",
                    "When this policy changes, the new version appears here with a new date. Pace Off is made by Attila Tamasi. Questions go to [info@nextcute.com](mailto:info@nextcute.com). The full policy, with your rights under the GDPR, is on [nextcute.com](https://nextcute.com/pace-off/privacy.html).")
        }
    }

    // MARK: - EULA

    private var eulaBody: some View {
        VStack(alignment: .leading, spacing: 14) {
            section("Apple's standard license",
                    "Pace Off is licensed to you under Apple's standard [Licensed Application End User License Agreement](https://www.apple.com/legal/internet-services/itunes/dev/stdeula/).")
            section("With our terms",
                    "The Terms of Service add what is specific to Pace Off, such as the note on medical advice. Where the two differ, Apple's agreement applies.")
        }
    }

    private func section(_ title: LocalizedStringKey, _ body: LocalizedStringKey) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.system(.headline, design: .rounded, weight: .semibold))
            Text(body)
                .font(.system(.body, design: .rounded))
                .foregroundStyle(.primary.opacity(0.85))
        }
    }

    private static var lastUpdated: String {
        String(localized: "December 2026")
    }
}

#Preview("Terms") {
    LegalView(document: .terms)
}

#Preview("Privacy") {
    LegalView(document: .privacy)
}
