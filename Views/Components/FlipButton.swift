//
//  FlipButton.swift
//  Shutter
//
//  52px circle button to flip between front and back camera
//

import SwiftUI

struct FlipButton: View {
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Circle()
                .fill(CameraColors.flipButtonFill)
                .frame(width: CameraGeometry.flipButtonSize, height: CameraGeometry.flipButtonSize)
                .background(
                    Circle()
                        .fill(.ultraThinMaterial)
                )
                .clipShape(Circle())
                .overlay(
                    Image(systemName: "arrow.triangle.2.circlepath.camera.fill")
                        .font(.system(size: 20, weight: .medium))
                        .foregroundColor(.white)
                )
        }
    }
}
