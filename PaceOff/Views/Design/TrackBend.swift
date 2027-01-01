// TrackBend.swift
// A running-track bend, drawn rather than shipped as an image so it scales
// to any frame: a quarter of a ring whose centre sits at the
// bottom-trailing corner, orange lanes split by white lines. It sits in
// the corner of the hero cards on Today and Plan.

import SwiftUI

struct TrackBend: View {

    /// Centre of the ring as a unit point of the frame. It
    /// usually sits at the bottom-trailing corner.
    var center: UnitPoint = .bottomTrailing
    /// Radius of the track's centre line, as a fraction of the frame width.
    var radius: CGFloat = 0.72
    /// Width of the track, as a fraction of the frame width.
    var width: CGFloat = 0.36

    var body: some View {
        GeometryReader { geo in
            let c = CGPoint(x: center.x * geo.size.width, y: center.y * geo.size.height)
            let r = radius * geo.size.width
            let band = width * geo.size.width
            let line = max(1.5, band * 0.014)

            ZStack {
                TrackArc(center: c, radius: r)
                    .stroke(
                        AngularGradient(
                            colors: [BrandPalette.trackDeep, BrandPalette.track, BrandPalette.trackLight],
                            center: center,
                            startAngle: .degrees(180),
                            endAngle: .degrees(270)
                        ),
                        style: StrokeStyle(lineWidth: band, lineCap: .butt)
                    )
                    .shadow(color: BrandPalette.navy.opacity(0.4), radius: band * 0.09, y: band * 0.06)

                // Three white lines split the track into four lanes.
                ForEach(1..<4) { lane in
                    TrackArc(center: c, radius: r - band / 2 + band * CGFloat(lane) / 4)
                        .stroke(.white.opacity(0.85), lineWidth: line)
                }
            }
        }
        .accessibilityHidden(true)
    }
}

/// A quarter ring's centre line, from the leading side round to the top.
private struct TrackArc: Shape {
    let center: CGPoint
    let radius: CGFloat

    func path(in rect: CGRect) -> Path {
        var path = Path()
        let steps = 96
        for step in 0...steps {
            let angle = Double.pi + Double.pi / 2 * Double(step) / Double(steps)
            let point = CGPoint(
                x: center.x + radius * CGFloat(cos(angle)),
                y: center.y + radius * CGFloat(sin(angle))
            )
            if step == 0 { path.move(to: point) } else { path.addLine(to: point) }
        }
        return path
    }
}

#Preview("Track in a card") {
    ZStack(alignment: .bottomTrailing) {
        BrandPalette.cardGradient
        TrackBend(radius: 0.75, width: 0.27)
            .frame(width: 150, height: 150)
    }
    .frame(height: 200)
    .clipShape(RoundedRectangle(cornerRadius: CornerRadius.hero, style: .continuous))
    .padding()
}
