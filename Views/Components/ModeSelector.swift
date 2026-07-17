//
//  ModeSelector.swift
//  Shutter
//
//  Horizontally scrolling mode selector row
//

import SwiftUI

struct ModeSelector: View {
    @ObservedObject var camera: CameraManager

    private let modes: [CameraMode] = CameraMode.allCases

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: CameraGeometry.modeGap) {
                    ForEach(modes, id: \.self) { mode in
                        ModeButton(
                            mode: mode,
                            isActive: camera.cameraMode == mode,
                            isDisabled: camera.isRecording || camera.panoActive,
                            action: { camera.setMode(mode) }
                        )
                        .id(mode)
                    }
                }
                .padding(.horizontal, CameraGeometry.modePadding)
            }
            .scrollClipDisabled()
            .onAppear {
                // Scroll to center on Photo mode initially
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
                    withAnimation {
                        proxy.scrollTo(camera.cameraMode, anchor: .center)
                    }
                }
            }
            .onChange(of: camera.cameraMode) { _, newMode in
                withAnimation(.easeInOut(duration: 0.2)) {
                    proxy.scrollTo(newMode, anchor: .center)
                }
            }
        }
    }
}

struct ModeButton: View {
    let mode: CameraMode
    let isActive: Bool
    let isDisabled: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(mode.rawValue)
                .font(CameraTypography.modeLabel)
                .tracking(0.6)
                .foregroundColor(isActive ? CameraColors.accent : CameraColors.textDimmed)
                .padding(.vertical, 4)
                .padding(.horizontal, 2)
        }
        .disabled(isDisabled)
        .opacity(isDisabled && !isActive ? 0.5 : 1.0)
    }
}
