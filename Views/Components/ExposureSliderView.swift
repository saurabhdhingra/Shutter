//
//  ExposureSliderView.swift
//  Shutter
//
//  Conditional exposure slider with -2 to +2 range
//

import SwiftUI

struct ExposureSliderView: View {
    @ObservedObject var camera: CameraManager
    @State private var localExposure: Float = 0

    var body: some View {
        HStack(spacing: 10) {
            Text("-")
                .font(CameraTypography.exposureLabel)
                .foregroundColor(CameraColors.accent.opacity(0.7))

            Slider(value: $localExposure, in: -2...2, step: 0.1)
                .tint(CameraColors.accent)
                .frame(width: 150)
                .onChange(of: localExposure) { _, newValue in
                    camera.setExposureBias(newValue)
                }

            Text("+")
                .font(CameraTypography.exposureLabel)
                .foregroundColor(CameraColors.accent.opacity(0.7))

            Text(exposureLabel)
                .font(CameraTypography.exposureLabel)
                .foregroundColor(CameraColors.accent)
                .frame(minWidth: 34, alignment: .trailing)
        }
        .padding(.vertical, 8)
        .padding(.horizontal, 16)
        .glassMaterial(radius: 20)
        .onAppear {
            localExposure = camera.exposureBias
        }
    }

    private var exposureLabel: String {
        if localExposure > 0 {
            return String(format: "+%.1f", localExposure)
        } else if localExposure < 0 {
            return String(format: "%.1f", localExposure)
        } else {
            return "0.0"
        }
    }
}
