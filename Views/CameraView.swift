//
//  CameraView.swift
//  Shutter
//
//  Full-screen camera view with glassy translucent controls
//

import SwiftUI
import Photos
internal import AVFoundation

struct CameraView: View {
    @StateObject private var camera = CameraManager()

    // UI State
    @State private var showFocusIndicator = false
    @State private var focusLocation: CGPoint = .zero
    @State private var isFlashing = false

    var body: some View {
        GeometryReader { geometry in
            ZStack {
                // Background fallback gradient
                viewfinderBackground

                // Camera Preview
                CameraPreview(
                    session: camera.session,
                    onTapToFocus: { devicePoint, screenPoint in
                        camera.focus(at: devicePoint)
                        showFocusAnimation(at: screenPoint)
                    },
                    onPinchToZoom: { scale in
                        camera.handlePinchZoom(scale: scale)
                    },
                    onPinchEnded: {
                        camera.finishPinchZoom()
                    }
                )
                .ignoresSafeArea()

                // Night mode warm wash
                nightModeOverlay

                // Aspect letterbox tint
                letterboxTint

                // Capture flash
                CaptureFlashOverlay(isFlashing: $isFlashing)

                // Permission denied fallback
                if camera.permissionDenied {
                    permissionDeniedView
                }

                // Focus indicator
                if showFocusIndicator {
                    FocusIndicator()
                        .position(focusLocation)
                }

                // Panorama sweep strip
                if camera.cameraMode == .pano {
                    PanoOverlay(camera: camera)
                        .ignoresSafeArea()
                        .transition(.opacity)
                }

                // Controls overlay
                controlsOverlay(geometry: geometry)

                // Zoom dial overlay (when dragging)
                if camera.zoomDialOpen {
                    ZoomDialOverlay(camera: camera)
                        .transition(.opacity)
                }

                // Recording indicator
                if camera.isRecording {
                    recordingIndicatorOverlay
                }
            }
        }
        .onAppear {
            camera.checkPermissionsAndSetup()
        }
        .preferredColorScheme(.dark)
    }

    // MARK: - Viewfinder Background

    private var viewfinderBackground: some View {
        RadialGradient(
            colors: [CameraColors.viewfinderGradientStart, CameraColors.viewfinderGradientEnd],
            center: .init(x: 0.5, y: 0.3),
            startRadius: 0,
            endRadius: UIScreen.main.bounds.height * 0.9
        )
        .ignoresSafeArea()
    }

    // MARK: - Night Mode Overlay

    private var nightModeOverlay: some View {
        CameraColors.nightWash
            .ignoresSafeArea()
            .opacity(camera.nightModeEnabled ? 1 : 0)
            .animation(.easeInOut(duration: CameraAnimations.nightWash), value: camera.nightModeEnabled)
            .allowsHitTesting(false)
    }

    // MARK: - Letterbox Tint

    /// Dims the preview outside the capture window (full width, height =
    /// width × aspect) instead of blacking it out, so what's excluded stays visible.
    private var letterboxTint: some View {
        GeometryReader { geometry in
            let windowHeight = min(geometry.size.width * camera.aspectRatio.aspectValue, geometry.size.height)
            let barHeight = (geometry.size.height - windowHeight) / 2

            VStack(spacing: 0) {
                Rectangle()
                    .fill(Color.black.opacity(0.5))
                    .frame(height: barHeight)

                Spacer()

                Rectangle()
                    .fill(Color.black.opacity(0.5))
                    .frame(height: barHeight)
            }
            .animation(.easeInOut(duration: CameraAnimations.letterbox), value: camera.aspectRatio)
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
    }

    // MARK: - Permission Denied View

    private var permissionDeniedView: some View {
        VStack {
            Spacer()
            Text("Allow camera access to see the live viewfinder.")
                .font(.system(size: 15))
                .foregroundColor(.white.opacity(0.6))
                .multilineTextAlignment(.center)
                .padding(.horizontal, 40)
                .lineSpacing(4)
            Spacer()
        }
    }

    // MARK: - Recording Indicator

    private var recordingIndicatorOverlay: some View {
        VStack {
            RecordingIndicator(elapsed: camera.recordingElapsed)
                .padding(.top, 92)
            Spacer()
        }
    }

    // MARK: - Controls Overlay

    private func controlsOverlay(geometry: GeometryProxy) -> some View {
        VStack(spacing: 0) {
            // Top control pill
            TopControlPill(camera: camera)
                .padding(.top, 12)

            // Exposure slider (conditional)
            if camera.showExposureSlider {
                ExposureSliderView(camera: camera)
                    .padding(.top, 12)
                    .transition(.opacity.combined(with: .scale(scale: 0.95)))
            }

            Spacer()

            // Zoom control (pill + draggable dial); hidden during a pano sweep.
            // Opacity keeps the layout stable rather than reflowing the bottom bar.
            ZoomControl(camera: camera)
                .padding(.bottom, 24)
                .opacity(camera.panoActive ? 0 : 1)
                .allowsHitTesting(!camera.panoActive)

            // Mode selector; hidden during a pano sweep. Sits lower than the
            // handoff spec so it clears the letterbox tint boundary.
            ModeSelector(camera: camera)
                .padding(.bottom, 10)
                .opacity(camera.panoActive ? 0 : 1)
                .allowsHitTesting(!camera.panoActive)

            // Bottom bar
            bottomBar
                .padding(.horizontal, 34)
                .padding(.bottom, 34)
        }
        .animation(.easeInOut(duration: 0.2), value: camera.showExposureSlider)
        .animation(.easeInOut(duration: 0.2), value: camera.panoActive)
    }

    // MARK: - Bottom Bar

    private var bottomBar: some View {
        HStack {
            // Gallery thumbnail
            GalleryThumbnail(image: camera.lastCapturedImage) {
                openPhotosApp()
            }

            Spacer()

            // Shutter button
            ShutterButton(camera: camera) {
                handleCapture()
            }

            Spacer()

            // Flip button
            FlipButton {
                camera.switchCamera()
            }
            .disabled(camera.isRecording || camera.panoActive)
            .opacity(camera.isRecording || camera.panoActive ? 0.5 : 1.0)
        }
    }

    // MARK: - Actions

    private func handleCapture() {
        // Trigger flash animation for photo modes with flash enabled (not Pano,
        // where the shutter starts/stops the sweep)
        if !camera.cameraMode.isVideoFamily && camera.cameraMode != .pano && camera.flashMode != .off {
            isFlashing = true
        }

        camera.capture()
    }

    private func showFocusAnimation(at screenPoint: CGPoint) {
        focusLocation = screenPoint
        showFocusIndicator = true

        DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) {
            withAnimation {
                showFocusIndicator = false
            }
        }
    }

    private func openPhotosApp() {
        if let url = URL(string: "photos-redirect://") {
            UIApplication.shared.open(url)
        }
    }
}

// MARK: - Focus Indicator

struct FocusIndicator: View {
    @State private var scale: CGFloat = 1.5
    @State private var opacity: Double = 1.0

    var body: some View {
        RoundedRectangle(cornerRadius: 4)
            .stroke(CameraColors.accent, lineWidth: 2)
            .frame(width: 80, height: 80)
            .scaleEffect(scale)
            .opacity(opacity)
            .onAppear {
                withAnimation(.easeOut(duration: 0.3)) {
                    scale = 1.0
                }
                withAnimation(.easeOut(duration: 0.8).delay(0.5)) {
                    opacity = 0.0
                }
            }
    }
}

// MARK: - Preview

#Preview {
    CameraView()
}
