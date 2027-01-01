// AuthGateView.swift
// First screen of a fresh install: sign in with Apple, or go on without an
// account. Legal links sit at the bottom; the rest of the screen is the
// brand hero, over the photo of a runner at dawn.

import SwiftUI
import AuthenticationServices

struct AuthGateView: View {

    /// Moves on to onboarding, signed in or not.
    let onContinue: () -> Void

    @Environment(AppleSignInService.self) private var appleSignIn

    @State private var errorMessage: String?

    var body: some View {
        BrandHero(
            headline: "Show up. Run anyway.",
            subtitle: "A no-excuses running coach in your pocket."
        ) {
            VStack(spacing: 18) {
                if let errorMessage {
                    Text(errorMessage)
                        .font(.system(.footnote, design: .rounded, weight: .medium))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                        .background(.black.opacity(0.25),
                                    in: Capsule())
                        .transition(.opacity)
                }

                SignInWithAppleButton(.continue) { request in
                    request.requestedScopes = [.fullName]
                } onCompletion: { result in
                    handleResult(result)
                }
                .signInWithAppleButtonStyle(.white)
                .frame(height: 52)
                .clipShape(Capsule())
                .shadow(color: .black.opacity(0.18), radius: 12, x: 0, y: 6)
                .accessibilityHint("Continue with your Apple ID")

                Button(action: onContinue) {
                    Text("Continue without an account")
                        .font(.system(.body, design: .rounded, weight: .semibold))
                        .foregroundStyle(.white)
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                LegalLinksFooter(style: .overlay)
                    .padding(.top, 4)
            }
        }
    }

    private func handleResult(_ result: Result<ASAuthorization, Error>) {
        Task { @MainActor in
            let ok = appleSignIn.handleAuthorization(result)
            if ok {
                withAnimation(.easeInOut) { errorMessage = nil }
                onContinue()
            } else if case .failure(let error) = result,
                      (error as? ASAuthorizationError)?.code != .canceled {
                withAnimation(.easeInOut) {
                    errorMessage = String(localized: "Sign in didn't complete. Please try again.")
                }
            }
        }
    }
}

#Preview {
    AuthGateView(onContinue: {})
        .environment(AppleSignInService.shared)
}
