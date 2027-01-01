// SplashView.swift
// First view shown on a first launch. It opens on the same picture as the
// system launch screen (the lark in the middle of plain navy, from
// Info.plist's UILaunchScreen), so the two read as one; the name fades in
// under it, then `onFinished` hands off to whatever flow stage comes next.

import SwiftUI

struct SplashView: View {

    let onFinished: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var wordmarkOffset: CGFloat = 12
    @State private var wordmarkOpacity: Double = 0

    var body: some View {
        ZStack {
            BrandPalette.navy

            LarkMark()
                .overlay(alignment: .bottom) {
                    Text("Runlark")
                        .scaledFont(size: 40, weight: .heavy, design: .rounded)
                        .lineLimit(1)
                        .fixedSize()
                        .foregroundStyle(.white)
                        .offset(y: 72 + wordmarkOffset)
                        .opacity(wordmarkOpacity)
                }
        }
        // The launch screen centres on the whole display, not the safe area.
        .ignoresSafeArea()
        .onAppear { runAnimation() }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Runlark")
    }

    private func runAnimation() {
        if reduceMotion { wordmarkOffset = 0 }
        withAnimation(.easeOut(duration: 0.5).delay(0.1)) {
            wordmarkOffset = 0
            wordmarkOpacity = 1
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.1) {
            onFinished()
        }
    }
}

#Preview {
    SplashView(onFinished: {})
}
