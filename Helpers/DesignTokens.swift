//
//  DesignTokens.swift
//  Shutter
//
//  Design tokens from Camera.dc.html spec
//

import SwiftUI

// MARK: - Colors

enum CameraColors {
    static let accent = Color(hex: 0xFFD60A)           // System yellow - active states
    static let record = Color(hex: 0xFF453A)           // Record/destructive red
    static let textPrimary = Color.white.opacity(0.92)
    static let textDimmed = Color.white.opacity(0.55)

    static let glassFill = Color(red: 20/255, green: 20/255, blue: 22/255).opacity(0.42)
    static let flipButtonFill = Color(red: 60/255, green: 64/255, blue: 64/255).opacity(0.55)
    static let glassBorder = Color.white.opacity(0.12)

    static let nightWash = Color(red: 255/255, green: 180/255, blue: 90/255).opacity(0.10)

    // Viewfinder fallback gradient
    static let viewfinderGradientStart = Color(hex: 0x1B1B1F)
    static let viewfinderGradientEnd = Color(hex: 0x050506)
}

// MARK: - Geometry

enum CameraGeometry {
    // Blur
    static let controlsBlur: CGFloat = 18
    static let recChipBlur: CGFloat = 14

    // Radii
    static let pillRadius: CGFloat = 22
    static let zoomPillRadius: CGFloat = 26
    static let thumbnailRadius: CGFloat = 10
    static let recSquareRadius: CGFloat = 7

    // Sizes
    static let shutterOuter: CGFloat = 74
    static let shutterRing: CGFloat = 4
    static let shutterInnerIdle: CGFloat = 62
    static let shutterInnerRecording: CGFloat = 26

    static let thumbnailSize: CGFloat = 52
    static let flipButtonSize: CGFloat = 52
    static let zoomButtonSize: CGFloat = 40

    static let topButtonHeight: CGFloat = 36
    static let topButtonWidth: CGFloat = 40
    static let topButtonWidthWide: CGFloat = 44

    // Mode selector
    static let modeGap: CGFloat = 26
    static let modePadding: CGFloat = 40
}

// MARK: - Typography

enum CameraTypography {
    static let modeLabel = Font.system(size: 12, weight: .bold)
    static let zoomLabel = Font.system(size: 13, weight: .bold)
    static let aspectLabel = Font.system(size: 12, weight: .bold)
    static let exposureLabel = Font.system(size: 12, weight: .semibold)
    static let timerLabel = Font.system(size: 14, weight: .semibold).monospacedDigit()
}

// MARK: - Animation Durations

enum CameraAnimations {
    static let nightWash: Double = 0.3
    static let letterbox: Double = 0.25
    static let zoom: Double = 0.28
    static let shutterMorph: Double = 0.18
    static let captureFlash: Double = 0.5
    static let recPulse: Double = 1.0
}

// MARK: - Color Extension

extension Color {
    init(hex: UInt, alpha: Double = 1.0) {
        self.init(
            red: Double((hex >> 16) & 0xFF) / 255.0,
            green: Double((hex >> 8) & 0xFF) / 255.0,
            blue: Double(hex & 0xFF) / 255.0,
            opacity: alpha
        )
    }
}

// MARK: - Glass Material Modifier

struct GlassMaterial: ViewModifier {
    var radius: CGFloat = CameraGeometry.pillRadius
    var padding: CGFloat = 0

    func body(content: Content) -> some View {
        content
            .padding(padding)
            .background(
                RoundedRectangle(cornerRadius: radius)
                    .fill(CameraColors.glassFill)
                    .background(
                        RoundedRectangle(cornerRadius: radius)
                            .fill(.ultraThinMaterial)
                    )
            )
            .overlay(
                RoundedRectangle(cornerRadius: radius)
                    .stroke(CameraColors.glassBorder, lineWidth: 0.5)
            )
    }
}

extension View {
    func glassMaterial(radius: CGFloat = CameraGeometry.pillRadius, padding: CGFloat = 0) -> some View {
        modifier(GlassMaterial(radius: radius, padding: padding))
    }
}
