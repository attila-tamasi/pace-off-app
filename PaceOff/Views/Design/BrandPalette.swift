// BrandPalette.swift
// Shared brand styling, from the Runlark artwork: near-black navy and the
// indigo of a sky before sunrise, with the lark's orange. The splash, auth
// gate, onboarding and the Today hero all draw from here, so the app and
// its icon read as one piece.

import SwiftUI
import UIKit

enum BrandPalette {

    // MARK: - Colours

    /// Indigo, the lightest of the night sky.
    static let dusk = Color(red: 0.16, green: 0.20, blue: 0.43)
    /// Darker indigo, the middle of the gradients.
    static let indigo = Color(red: 0.09, green: 0.13, blue: 0.32)
    /// Dark blue, where a card's gradient ends. Also text on white buttons.
    static let midnight = Color(red: 0.04, green: 0.07, blue: 0.23)
    /// The icon's near-black navy; `LaunchBackground` is the same colour.
    static let navy = Color(red: 0.004, green: 0.035, blue: 0.165)

    /// Orange dark enough to hold white text (5.2:1): a selected tile or day.
    static let ember = Color(red: 0.76, green: 0.25, blue: 0.05)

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

    /// Fitness and the plan, as text, symbols and lines: VO₂ max, race times
    /// and planned sessions, next to the orange of running.
    static let fitness = adaptive(light: (0.24, 0.31, 0.71), dark: (0.58, 0.67, 1.00),
                                  lightHigh: (0.16, 0.21, 0.54), darkHigh: (0.74, 0.80, 1.00))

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

    /// Full-bleed background: dusk at the top to navy at the bottom.
    static var heroGradient: LinearGradient {
        LinearGradient(
            colors: [dusk, indigo, midnight, navy],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
    }

    /// Card-sized hero gradient. Stops at midnight, so the card still stands
    /// off a black background in Dark Mode.
    static var cardGradient: LinearGradient {
        LinearGradient(
            colors: [dusk, midnight],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
    }

    /// The glow behind a screen's title: dawn in light mode, night in dark.
    static let skyWash = adaptive(light: (1.00, 0.72, 0.52), dark: (0.20, 0.25, 0.54),
                                  lightHigh: (1.00, 0.72, 0.52), darkHigh: (0.20, 0.25, 0.54))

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

/// The lark alone, without the icon's tile, for dark backdrops. The launch
/// screen shows the same picture at its own size, `LarkMark.launchWidth`.
struct LarkMark: View {
    static let launchWidth: CGFloat = 128

    var width: CGFloat = LarkMark.launchWidth

    var body: some View {
        Image("LarkMark")
            .resizable()
            .scaledToFit()
            .frame(width: width)
            .accessibilityHidden(true)
    }
}

/// "runlark." as the artwork draws it, for dark backdrops: lowercase in the
/// logo only, the name in text is Runlark. It grows with the text size.
struct Wordmark: View {
    @ScaledMetric private var width: CGFloat

    init(width: CGFloat) {
        _width = ScaledMetric(wrappedValue: width, relativeTo: .largeTitle)
    }

    var body: some View {
        Image("Wordmark")
            .resizable()
            .scaledToFit()
            .frame(idealWidth: width, maxWidth: width)
            .accessibilityLabel("Runlark")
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
