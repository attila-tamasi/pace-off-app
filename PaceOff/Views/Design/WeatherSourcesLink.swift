// WeatherSourcesLink.swift
// Apple Weather's name and the link to its data sources, which its terms ask
// for wherever an app shows weather.

import SwiftUI

struct WeatherSourcesLink: View {
    var body: some View {
        Link(destination: RunWeatherService.sourcesURL) {
            HStack(spacing: 4) {
                Text(verbatim: RunWindow.attribution)
                Text("· Data sources")
            }
            .font(.system(.footnote, design: .rounded))
            .foregroundStyle(Color.accentColor)
            .frame(minHeight: 28)
            .contentShape(Rectangle())
        }
        .accessibilityLabel("Apple Weather data sources")
    }
}
