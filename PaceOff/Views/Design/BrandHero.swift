// BrandHero.swift
// Full-screen brand composition for the auth gate, the first screen a new
// runner can act on: the photo of a runner at dawn, the lark, the wordmark,
// a headline and subtitle, and a bottom-pinned footer slot.

import SwiftUI

struct BrandHero<Footer: View>: View {

    let headline: LocalizedStringKey
    let subtitle: LocalizedStringKey
    /// Bottom-pinned content (CTA buttons, legal links, etc.).
    let footer: () -> Footer

    @State private var sloganOpacity: Double = 0
    @State private var sloganOffset: CGFloat = 16
    @State private var footerOpacity: Double = 0
    @State private var footerOffset: CGFloat = 24
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize

    init(
        headline: LocalizedStringKey,
        subtitle: LocalizedStringKey,
        @ViewBuilder footer: @escaping () -> Footer
    ) {
        self.headline = headline
        self.subtitle = subtitle
        self.footer = footer
    }

    var body: some View {
        GeometryReader { geo in
            ScrollView {
                content
                    .frame(maxWidth: .infinity, minHeight: geo.size.height)
            }
            .scrollBounceBehavior(.basedOnSize)
            .scrollIndicators(.hidden)
        }
        .background {
            ZStack {
                photo
                shade
            }
        }
        .onAppear { runEntryAnimations() }
    }

    /// Fills the screen and keeps the runner in the middle. Its own colours
    /// are dark at the top and the bottom, in light and Dark Mode alike.
    private var photo: some View {
        BrandPalette.navy
            .overlay {
                Image("WelcomePhoto")
                    .resizable()
                    .scaledToFill()
            }
            .clipped()
            .ignoresSafeArea()
            .accessibilityHidden(true)
    }

    /// Darkens the photo where white text crosses it: under the headline and
    /// the footer, or under everything once large text scrolls over the
    /// whole screen.
    private var shade: some View {
        LinearGradient(
            stops: typeSize.isAccessibilitySize
                ? [.init(color: BrandPalette.navy.opacity(0.8), location: 0),
                   .init(color: BrandPalette.navy.opacity(0.8), location: 1)]
                : [.init(color: BrandPalette.navy.opacity(0.6), location: 0),
                   .init(color: BrandPalette.navy.opacity(0.5), location: 0.34),
                   .init(color: BrandPalette.navy.opacity(0), location: 0.48),
                   .init(color: BrandPalette.navy.opacity(0), location: 0.6),
                   .init(color: BrandPalette.navy.opacity(0.85), location: 0.8),
                   .init(color: BrandPalette.navy.opacity(0.95), location: 1)],
            startPoint: .top, endPoint: .bottom
        )
        .ignoresSafeArea()
    }

    private var content: some View {
        VStack(spacing: 0) {
            VStack(spacing: 12) {
                LarkMark(width: 104)

                Text("Runlark")
                    .scaledFont(size: 40, weight: .heavy, design: .rounded)
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                    .foregroundStyle(.white)
                    .shadow(color: .black.opacity(0.25), radius: 6, x: 0, y: 2)

                VStack(spacing: 8) {
                    Text(headline)
                        .font(.system(.title2, design: .rounded, weight: .bold))
                        .foregroundStyle(.white)
                        .multilineTextAlignment(.center)
                    Text(subtitle).brandSubtitle()
                }
                .padding(.horizontal, 28)
                .opacity(sloganOpacity)
                .offset(y: sloganOffset)
            }
            .padding(.top, 28)

            Spacer(minLength: 16)

            footer()
                .frame(maxWidth: 480)
                .opacity(footerOpacity)
                .offset(y: footerOffset)
                .padding(.horizontal, 24)
                .padding(.bottom, 32)
        }
    }

    private func runEntryAnimations() {
        // Reduce Motion: the copy fades in where it stands, without sliding.
        if reduceMotion {
            sloganOffset = 0
            footerOffset = 0
        }
        withAnimation(.easeOut(duration: 0.7).delay(0.15)) {
            sloganOpacity = 1
            sloganOffset = 0
        }
        withAnimation(reduceMotion ? .easeInOut(duration: 0.4).delay(0.55)
                                   : .spring(response: 0.6, dampingFraction: 0.78).delay(0.55)) {
            footerOpacity = 1
            footerOffset = 0
        }
    }
}

#Preview("Hero") {
    BrandHero(
        headline: "Show up. Run anyway.",
        subtitle: "A no-excuses running coach in your pocket."
    ) {
        Text("Footer slot").foregroundStyle(.white)
    }
}
