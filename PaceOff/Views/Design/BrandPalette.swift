// BrandPalette.swift
// Shared brand styling: a sky-to-deep-blue background with an orange
// running track, from the app's first icon. The splash, auth gate,
// onboarding and the Today hero all draw from here. The icon since is the
// orange lark on navy (`BrandMark`).

import SwiftUI
import UIKit

enum BrandPalette {

    // MARK: - Colours (the icon below is the first one)

    /// Light sky blue, the icon's top-leading corner.
    static let sky = Color(red: 0.17, green: 0.53, blue: 0.99)
    /// Mid blue, the bulk of the icon's background.
    static let blue = Color(red: 0.08, green: 0.38, blue: 0.94)
    /// Deep blue, the icon's bottom-trailing corner.
    static let deepBlue = Color(red: 0.04, green: 0.25, blue: 0.85)
    /// Darkest blue, only for the bottom of full-screen gradients.
    static let navy = Color(red: 0.02, green: 0.17, blue: 0.62)

    /// The track's light orange, where the bend ends at the top.
    static let trackLight = Color(red: 1.00, green: 0.62, blue: 0.11)
    /// The track's main orange. Also the colour of running data.
    static let track = Color(red: 0.99, green: 0.42, blue: 0.11)
    /// The track's deep orange, where the bend starts at the bottom.
    static let trackDeep = Color(red: 0.94, green: 0.31, blue: 0.10)

    // MARK: - Text colours

    // The bright colours above, and the system's green, orange, red and
    // teal, are too light for small text on a light card. Text takes these
    // instead: at least 4.5:1 on the grouped backgrounds, 7:1 with
    // Increase Contrast. Fills, bars and lines keep the bright ones.

    /// Running, as text.
    static let trackText = adaptive(light: (0.66, 0.22, 0.01), dark: (1.00, 0.60, 0.30),
                                    lightHigh: (0.52, 0.17, 0.00), darkHigh: (1.00, 0.72, 0.48))
    /// Good news: done, faster, on track.
    static let goodText = adaptive(light: (0.05, 0.45, 0.17), dark: (0.35, 0.85, 0.45),
                                   lightHigh: (0.02, 0.32, 0.11), darkHigh: (0.55, 0.93, 0.62))
    /// Worth a look: short of the target, ease off.
    static let cautionText = adaptive(light: (0.62, 0.33, 0.00), dark: (1.00, 0.68, 0.25),
                                      lightHigh: (0.44, 0.23, 0.00), darkHigh: (1.00, 0.80, 0.48))
    /// Stop or rest.
    static let stopText = adaptive(light: (0.78, 0.08, 0.10), dark: (1.00, 0.50, 0.47),
                                   lightHigh: (0.58, 0.03, 0.05), darkHigh: (1.00, 0.68, 0.66))
    /// Sleep and pace.
    static let tealText = adaptive(light: (0.02, 0.43, 0.49), dark: (0.35, 0.80, 0.88),
                                   lightHigh: (0.01, 0.30, 0.35), darkHigh: (0.60, 0.90, 0.95))

    private typealias RGB = (red: CGFloat, green: CGFloat, blue: CGFloat)

    /// A colour with light, dark and increased-contrast variants.
    private static func adaptive(light: RGB, dark: RGB, lightHigh: RGB, darkHigh: RGB) -> Color {
        Color(uiColor: UIColor { traits in
            let isDark = traits.userInterfaceStyle == .dark
            let isHigh = traits.accessibilityContrast == .high
            let rgb = isDark ? (isHigh ? darkHigh : dark) : (isHigh ? lightHigh : light)
            return UIColor(red: rgb.red, green: rgb.green, blue: rgb.blue, alpha: 1)
        })
    }

    // MARK: - Gradients

    /// Full-bleed hero background: sky at the top to navy at the bottom,
    /// as on the icon.
    static var heroGradient: LinearGradient {
        LinearGradient(
            colors: [sky, blue, deepBlue, navy],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
    }

    /// Card-sized hero gradient. Starts below the icon's sky blue, which is
    /// too light for small white text, and stops at deep blue so the card
    /// doesn't turn heavy.
    static var cardGradient: LinearGradient {
        LinearGradient(
            colors: [Color(red: 0.06, green: 0.36, blue: 0.90), deepBlue],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
    }

    /// Short orange gradient for bars and small fills.
    static var trackFill: LinearGradient {
        LinearGradient(colors: [trackDeep, trackLight], startPoint: .bottom, endPoint: .top)
    }

    /// Soft, slow drifting orb used as a backdrop accent. Two of these
    /// layered at different positions give a screen gentle colour without
    /// distracting from content.
    @ViewBuilder
    static func driftingOrb(color: Color, size: CGFloat) -> some View {
        Circle()
            .fill(color)
            .frame(width: size, height: size)
            .blur(radius: size * 0.45)
    }
}

// MARK: - Corner radii

/// The app's corner radii, one per kind of surface.
enum CornerRadius {
    /// The blue hero on Today and Plan, and Profile's identity card.
    static let hero: CGFloat = 26
    /// Every content card.
    static let card: CGFloat = 20
    /// Fields, choice tiles, banners and small standalone tiles.
    static let control: CGFloat = 14
    /// A surface or icon tile inside a card.
    static let inset: CGFloat = 8
    /// Chart bars and split bars.
    static let bar: CGFloat = 4
}

// MARK: - Brand mark

/// The app icon's artwork as an in-app image, with the icon's continuous
/// corner rounding. Decorative: the screens it sits on name the app in text.
struct BrandMark: View {
    var size: CGFloat = 92

    var body: some View {
        Image("BrandMark")
            .resizable()
            .interpolation(.high)
            .frame(width: size, height: size)
            .clipShape(RoundedRectangle(cornerRadius: size * 0.2237, style: .continuous))
            .accessibilityHidden(true)
    }
}

// MARK: - Soft glow modifier

extension View {
    /// Soft outer glow, so a hero glyph reads as luminous against its
    /// backdrop.
    func brandSoftGlow(color: Color = .white, radius: CGFloat = 30) -> some View {
        self
            .shadow(color: color.opacity(0.45), radius: radius, x: 0, y: 0)
            .shadow(color: color.opacity(0.25), radius: radius * 1.6, x: 0, y: 0)
    }
}

// MARK: - Slogan text style

struct BrandSloganStyle: ViewModifier {
    func body(content: Content) -> some View {
        content
            .scaledFont(size: 36, weight: .heavy, design: .rounded)
            .lineLimit(1)
            .minimumScaleFactor(0.5)
            .foregroundStyle(.white)
            .multilineTextAlignment(.center)
            .shadow(color: .black.opacity(0.25), radius: 6, x: 0, y: 2)
    }
}

struct BrandSubtitleStyle: ViewModifier {
    func body(content: Content) -> some View {
        content
            .font(.system(.title3, design: .rounded, weight: .medium))
            .foregroundStyle(.white.opacity(0.9))
            .multilineTextAlignment(.center)
            .shadow(color: .black.opacity(0.2), radius: 4, x: 0, y: 1)
    }
}

extension View {
    func brandSlogan() -> some View { modifier(BrandSloganStyle()) }
    func brandSubtitle() -> some View { modifier(BrandSubtitleStyle()) }
}
