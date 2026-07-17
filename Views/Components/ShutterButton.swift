//
//  ShutterButton.swift
//  Shutter
//
//  Animated shutter button: white circle for photo, red for video, square when recording
//

import SwiftUI

struct ShutterButton: View {
    @ObservedObject var camera: CameraManager
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            ZStack {
                // Outer ring - always white
                Circle()
                    .stroke(Color.white, lineWidth: CameraGeometry.shutterRing)
                    .frame(width: CameraGeometry.shutterOuter, height: CameraGeometry.shutterOuter)

                // Inner shape - animates between states
                RoundedRectangle(cornerRadius: innerCornerRadius)
                    .fill(innerColor)
                    .frame(width: innerSize, height: innerSize)
                    .animation(.easeInOut(duration: CameraAnimations.shutterMorph), value: isCapturing)
                    .animation(.easeInOut(duration: CameraAnimations.shutterMorph), value: camera.cameraMode.isVideoFamily)
            }
        }
        .frame(width: CameraGeometry.shutterOuter, height: CameraGeometry.shutterOuter)
    }

    // MARK: - Computed Properties

    private var isVideoMode: Bool {
        camera.cameraMode.isVideoFamily
    }

    /// Recording or mid-panorama-sweep: both show the red stop square
    private var isCapturing: Bool {
        camera.isRecording || camera.panoActive
    }

    private var innerColor: Color {
        isVideoMode || camera.panoActive ? CameraColors.record : .white
    }

    private var innerSize: CGFloat {
        isCapturing ? CameraGeometry.shutterInnerRecording : CameraGeometry.shutterInnerIdle
    }

    private var innerCornerRadius: CGFloat {
        isCapturing ? CameraGeometry.recSquareRadius : CameraGeometry.shutterInnerIdle / 2
    }
}
