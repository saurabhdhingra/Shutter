//
//  ZoomControl.swift
//  Shutter
//
//  Zoom control with preset pill + draggable arc dial
//

import SwiftUI

// MARK: - Zoom Control (Pill + Gesture)

struct ZoomControl: View {
    @ObservedObject var camera: CameraManager

    @State private var isDragging = false
    @State private var dragStartLogZoom: CGFloat = 0
    @State private var pillFrame: CGRect = .zero

    // Spec: 16° of arc per zoom doubling, clamped to 0.5×–8×;
    // the dial opens only after ~6px so a plain tap still selects a preset
    private let degreesPerDoubling: CGFloat = 16
    private let minLogZoom: CGFloat = -1  // log2(0.5)
    private let maxLogZoom: CGFloat = 3   // log2(8)
    private let dragThreshold: CGFloat = 6
    private let buttonSpacing: CGFloat = 3
    private let pillPadding: CGFloat = 4

    var body: some View {
        presetPill
            .opacity(camera.zoomDialOpen ? 0 : 1)
            .contentShape(Rectangle())
            .onGeometryChange(for: CGRect.self) { proxy in
                proxy.frame(in: .global)
            } action: { frame in
                pillFrame = frame
            }
            .gesture(zoomDrag)
            .frame(height: 48)
    }

    // MARK: - Preset Pill

    private var presetPill: some View {
        HStack(spacing: buttonSpacing) {
            ForEach(camera.availableZoomPresets, id: \.self) { preset in
                presetCircle(for: preset)
            }
        }
        .padding(pillPadding)
        .glassMaterial(radius: CameraGeometry.zoomPillRadius)
    }

    private func presetCircle(for preset: CGFloat) -> some View {
        let isActive = preset == nearestPreset

        return Text(presetLabel(for: preset, active: isActive))
            .font(CameraTypography.zoomLabel)
            .tracking(-0.2)
            .foregroundColor(isActive ? CameraColors.accent : CameraColors.textPrimary)
            .frame(width: CameraGeometry.zoomButtonSize, height: CameraGeometry.zoomButtonSize)
            .background(
                Circle()
                    .fill(isActive ? Color.black.opacity(0.55) : Color.clear)
            )
    }

    private var nearestPreset: CGFloat {
        camera.availableZoomPresets.min {
            abs($0 - camera.currentZoom) < abs($1 - camera.currentZoom)
        } ?? 1.0
    }

    private func presetLabel(for preset: CGFloat, active: Bool) -> String {
        let base = preset < 1
            ? String(format: ".%d", Int(preset * 10))
            : String(format: "%d", Int(preset))
        return active ? "\(base)×" : base
    }

    // MARK: - Drag Handling

    private var zoomDrag: some Gesture {
        DragGesture(minimumDistance: 0, coordinateSpace: .global)
            .onChanged { value in
                if !isDragging {
                    isDragging = true
                    dragStartLogZoom = log2(camera.currentZoom)
                }

                let moved = hypot(value.translation.width, value.translation.height)
                guard camera.zoomDialOpen || moved >= dragThreshold else { return }

                if !camera.zoomDialOpen {
                    withAnimation(.easeInOut(duration: 0.15)) {
                        camera.zoomDialOpen = true
                    }
                }

                let angleDelta = arcAngle(to: value.location) - arcAngle(to: value.startLocation)
                let logZoom = min(max(dragStartLogZoom + angleDelta / degreesPerDoubling, minLogZoom), maxLogZoom)
                camera.setZoom(pow(2, logZoom))
            }
            .onEnded { value in
                isDragging = false

                if camera.zoomDialOpen {
                    withAnimation(.easeInOut(duration: 0.15)) {
                        camera.zoomDialOpen = false
                    }
                } else if let preset = preset(at: value.startLocation) {
                    camera.setZoom(preset, ramped: true)
                }
            }
    }

    /// Angle (degrees) of a screen point around the dial pivot below the screen;
    /// 0° at the top of the arc, clockwise/right positive.
    private func arcAngle(to point: CGPoint) -> CGFloat {
        let screen = UIScreen.main.bounds
        let pivot = CGPoint(x: screen.width / 2, y: screen.height * 0.95)
        return atan2(point.x - pivot.x, pivot.y - point.y) * 180 / .pi
    }

    /// Preset under a global touch point; must stay in sync with the pill layout above.
    private func preset(at location: CGPoint) -> CGFloat? {
        let presets = camera.availableZoomPresets
        guard pillFrame.width > 0, !presets.isEmpty else { return nil }

        let x = location.x - pillFrame.minX - pillPadding
        let index = Int(floor(x / (CameraGeometry.zoomButtonSize + buttonSpacing)))
        return presets[max(0, min(index, presets.count - 1))]
    }
}

// MARK: - Zoom Dial Overlay (Full Screen)

struct ZoomDialOverlay: View {
    @ObservedObject var camera: CameraManager

    private let majorStops: [CGFloat] = [0.5, 1, 2, 3, 4, 5, 8]
    private let degreesPerDoubling: CGFloat = 16
    private let visibleArcDegrees: CGFloat = 33

    var body: some View {
        GeometryReader { geometry in
            let cx = geometry.size.width / 2
            let cy = geometry.size.height * 0.95
            let tickRadius = geometry.size.height * 0.29

            ZStack {
                ticksCanvas

                // Fixed yellow triangle indicator at the top of the arc
                Triangle()
                    .fill(CameraColors.accent)
                    .frame(width: 12, height: 9)
                    .position(x: cx, y: cy - tickRadius - 8)

                // Live readout
                Text(formatZoom(camera.currentZoom))
                    .font(.system(size: 24, weight: .bold))
                    .tracking(0.3)
                    .foregroundColor(CameraColors.accent)
                    .shadow(color: .black.opacity(0.6), radius: 8, x: 0, y: 1)
                    .position(x: cx, y: cy - tickRadius - 44)
            }
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
    }

    // MARK: - Ticks

    private var ticksCanvas: some View {
        Canvas { context, size in
            let cx = size.width / 2
            let cy = size.height * 0.95
            let tickRadius = size.height * 0.29
            let labelRadius = tickRadius + 24
            let currentLogZoom = log2(camera.currentZoom)
            let majorLogStops = majorStops.map { log2($0) }

            var labelContext = context
            labelContext.addFilter(.shadow(color: .black.opacity(0.55), radius: 4, x: 0, y: 1))

            // 15 minor ticks per doubling across log2(zoom) ∈ [-1, 3]
            for i in -15...45 {
                let logValue = CGFloat(i) / 15
                let displacement = (logValue - currentLogZoom) * degreesPerDoubling
                guard abs(displacement) <= visibleArcDegrees else { continue }

                let theta = displacement * .pi / 180
                let isMajor = majorLogStops.contains { abs($0 - logValue) < 0.02 }
                let isNearest = abs(displacement) < 1.2

                let tickWidth: CGFloat = isMajor ? 2.5 : 1.5
                let tickHeight: CGFloat = isMajor ? 20 : 11
                let tickColor: Color = isNearest
                    ? CameraColors.accent
                    : Color.white.opacity(isMajor ? 0.95 : 0.45)

                var tickContext = context
                tickContext.translateBy(x: cx + tickRadius * sin(theta), y: cy - tickRadius * cos(theta))
                tickContext.rotate(by: .degrees(displacement))
                let tickRect = CGRect(x: -tickWidth / 2, y: -tickHeight / 2, width: tickWidth, height: tickHeight)
                tickContext.fill(Path(roundedRect: tickRect, cornerRadius: 2), with: .color(tickColor))

                if isMajor {
                    let label = Text(formatZoom(pow(2, logValue)))
                        .font(.system(size: 12, weight: .bold))
                        .foregroundColor(isNearest ? CameraColors.accent : Color.white.opacity(0.9))
                    let labelPoint = CGPoint(x: cx + labelRadius * sin(theta), y: cy - labelRadius * cos(theta))
                    labelContext.draw(label, at: labelPoint)
                }
            }
        }
    }

    private func formatZoom(_ zoom: CGFloat) -> String {
        if zoom < 0.95 {
            return String(format: ".%.0f", zoom * 10) + "×"
        }
        if abs(zoom - round(zoom)) < 0.05 {
            return String(format: "%.0f", zoom) + "×"
        }
        return String(format: "%.1f", zoom) + "×"
    }
}

// MARK: - Triangle Shape

struct Triangle: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.midX, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.minX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
        path.closeSubpath()
        return path
    }
}
