//
//  PanoOverlay.swift
//  Shutter
//
//  Panorama sweep strip: level baseline, progress scrim, and guide arrow
//

import SwiftUI

struct PanoOverlay: View {
    @ObservedObject var camera: CameraManager

    private let stripHeight: CGFloat = 116
    private let stripCornerRadius: CGFloat = 5
    private let arrowSize: CGFloat = 30

    var body: some View {
        GeometryReader { geometry in
            let stripWidth = geometry.size.width * 0.74

            ZStack {
                // Soft scrim dims everything outside the capture strip
                Color.black.opacity(0.28)
                    .overlay(
                        RoundedRectangle(cornerRadius: stripCornerRadius)
                            .frame(width: stripWidth, height: stripHeight)
                            .blendMode(.destinationOut)
                    )
                    .compositingGroup()

                captureStrip(width: stripWidth)

                promptChip
                    .offset(y: stripHeight / 2 + 30)
            }
            .frame(width: geometry.size.width, height: geometry.size.height)
        }
        .allowsHitTesting(false)
    }

    // MARK: - Capture Strip

    private func captureStrip(width: CGFloat) -> some View {
        ZStack(alignment: .leading) {
            // Uncaptured region, pinned right; the captured left region shows
            // the live viewfinder through
            HStack(spacing: 0) {
                Spacer(minLength: 0)
                Rectangle()
                    .fill(Color.black.opacity(0.5))
                    .frame(width: width * (1 - camera.panoProgress))
            }

            // Level baseline — the alignment guide the user keeps the arrow on
            Rectangle()
                .fill(Color.white.opacity(0.45))
                .frame(height: 2)

            // Leading edge with glow
            Rectangle()
                .fill(CameraColors.accent)
                .frame(width: 2)
                .shadow(color: CameraColors.accent.opacity(0.8), radius: 4)
                .offset(x: width * camera.panoProgress)

            // Guide arrow tracking the leading edge on the baseline
            Image(systemName: "arrowtriangle.right.fill")
                .font(.system(size: arrowSize))
                .foregroundColor(CameraColors.accent)
                .offset(x: width * camera.panoProgress - arrowSize / 2)
        }
        .frame(width: width, height: stripHeight)
        .clipShape(RoundedRectangle(cornerRadius: stripCornerRadius))
        .overlay(
            RoundedRectangle(cornerRadius: stripCornerRadius)
                .stroke(Color.white.opacity(0.4), lineWidth: 1)
        )
    }

    // MARK: - Prompt

    private var promptChip: some View {
        Text(camera.panoActive ? "Move continuously" : "Tap shutter, then pan right")
            .font(.system(size: 13, weight: .semibold))
            .tracking(0.2)
            .foregroundColor(.white)
            .padding(.vertical, 6)
            .padding(.horizontal, 14)
            .background(
                RoundedRectangle(cornerRadius: 13)
                    .fill(Color(red: 20/255, green: 20/255, blue: 22/255).opacity(0.5))
                    .background(
                        RoundedRectangle(cornerRadius: 13)
                            .fill(.ultraThinMaterial)
                    )
            )
    }
}
