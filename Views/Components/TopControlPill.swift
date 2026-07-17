//
//  TopControlPill.swift
//  Shutter
//
//  Top control pill with Flash, Live Photo, Night, Exposure, Aspect buttons
//

import SwiftUI

struct TopControlPill: View {
    @ObservedObject var camera: CameraManager

    var body: some View {
        HStack(spacing: 4) {
            // Flash
            Button(action: { camera.cycleFlash() }) {
                Image(systemName: flashIconName)
                    .font(.system(size: 16, weight: .medium))
                    .foregroundColor(flashColor)
                    .frame(width: CameraGeometry.topButtonWidthWide, height: CameraGeometry.topButtonHeight)
            }

            // Live Photo
            Button(action: { camera.toggleLivePhoto() }) {
                Image(systemName: "livephoto")
                    .font(.system(size: 17, weight: .medium))
                    .foregroundColor(livePhotoColor)
                    .frame(width: CameraGeometry.topButtonWidth, height: CameraGeometry.topButtonHeight)
            }

            // Night Mode
            Button(action: { camera.toggleNightMode() }) {
                Image(systemName: "moon.fill")
                    .font(.system(size: 15, weight: .medium))
                    .foregroundColor(nightColor)
                    .frame(width: CameraGeometry.topButtonWidth, height: CameraGeometry.topButtonHeight)
            }

            // Exposure
            Button(action: { camera.toggleExposureSlider() }) {
                Image(systemName: "plusminus.circle.fill")
                    .font(.system(size: 17, weight: .medium))
                    .foregroundColor(exposureColor)
                    .frame(width: CameraGeometry.topButtonWidth, height: CameraGeometry.topButtonHeight)
            }

            // Aspect Ratio
            Button(action: { camera.cycleAspectRatio() }) {
                Text(aspectLabel)
                    .font(CameraTypography.aspectLabel)
                    .foregroundColor(aspectColor)
                    .frame(height: CameraGeometry.topButtonHeight)
                    .padding(.horizontal, 8)
            }
        }
        .padding(.vertical, 7)
        .padding(.horizontal, 10)
        .glassMaterial(radius: CameraGeometry.pillRadius)
    }

    // MARK: - Flash

    private var flashIconName: String {
        switch camera.flashMode {
        case .off: return "bolt.slash.fill"
        case .auto: return "bolt.badge.automatic.fill"
        case .on: return "bolt.fill"
        }
    }

    private var flashColor: Color {
        camera.flashMode == .off ? CameraColors.textPrimary : CameraColors.accent
    }

    // MARK: - Live Photo

    private var livePhotoColor: Color {
        camera.livePhotoEnabled ? CameraColors.accent : CameraColors.textPrimary
    }

    // MARK: - Night Mode

    private var nightColor: Color {
        camera.nightModeEnabled ? CameraColors.accent : CameraColors.textPrimary
    }

    // MARK: - Exposure

    private var exposureColor: Color {
        (camera.showExposureSlider || camera.exposureBias != 0) ? CameraColors.accent : CameraColors.textPrimary
    }

    // MARK: - Aspect

    private var aspectLabel: String {
        camera.aspectRatio.rawValue
    }

    private var aspectColor: Color {
        (camera.aspectRatio == .ratio16x9 || camera.cameraMode == .square) ? CameraColors.accent : CameraColors.textPrimary
    }
}
