//
//  CaptureFlashOverlay.swift
//  Shutter
//
//  Full-screen white flash animation on photo capture
//

import SwiftUI

struct CaptureFlashOverlay: View {
    @Binding var isFlashing: Bool

    @State private var opacity: Double = 0

    var body: some View {
        Color.white
            .opacity(opacity)
            .ignoresSafeArea()
            .allowsHitTesting(false)
            .onChange(of: isFlashing) { _, newValue in
                if newValue {
                    triggerFlash()
                }
            }
    }

    private func triggerFlash() {
        // Keyframe: 0 -> 0.9 (at 12%) -> 0 over 0.5s
        withAnimation(.easeOut(duration: 0.06)) {
            opacity = 0.9
        }

        DispatchQueue.main.asyncAfter(deadline: .now() + 0.06) {
            withAnimation(.easeOut(duration: 0.44)) {
                opacity = 0
            }
        }

        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
            isFlashing = false
        }
    }
}
