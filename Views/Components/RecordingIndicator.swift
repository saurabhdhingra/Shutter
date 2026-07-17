//
//  RecordingIndicator.swift
//  Shutter
//
//  Pulsing red dot with MM:SS timer chip shown during recording
//

import SwiftUI

struct RecordingIndicator: View {
    let elapsed: Int

    @State private var isPulsing = false

    var body: some View {
        HStack(spacing: 7) {
            // Pulsing red dot
            Circle()
                .fill(CameraColors.record)
                .frame(width: 9, height: 9)
                .opacity(isPulsing ? 0.25 : 1.0)

            // Timer
            Text(formattedTime)
                .font(CameraTypography.timerLabel)
                .foregroundColor(.white)
        }
        .padding(.vertical, 5)
        .padding(.horizontal, 12)
        .background(
            RoundedRectangle(cornerRadius: 14)
                .fill(CameraColors.glassFill)
                .background(
                    RoundedRectangle(cornerRadius: 14)
                        .fill(.ultraThinMaterial)
                )
        )
        .onAppear {
            withAnimation(.easeInOut(duration: 0.5).repeatForever(autoreverses: true)) {
                isPulsing = true
            }
        }
    }

    private var formattedTime: String {
        let minutes = elapsed / 60
        let seconds = elapsed % 60
        return String(format: "%02d:%02d", minutes, seconds)
    }
}
