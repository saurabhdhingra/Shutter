//
//  Extenseions.swift
//  Shutter
//
//  Created by Saurabh Dhingra on 23/12/25.
//

internal import AVFoundation

extension AVCaptureDevice {
    // Helper to find high frame rate formats for Slo-Mo:
    // highest frame rate wins, ties broken by resolution
    func findBestSloMoFormat() -> AVCaptureDevice.Format? {
        let candidates = formats.compactMap { format -> (format: AVCaptureDevice.Format, frameRate: Float64, width: Int32)? in
            guard let maxFrameRate = format.videoSupportedFrameRateRanges.map(\.maxFrameRate).max(),
                  maxFrameRate >= 120 else { return nil }
            return (format, maxFrameRate, format.formatDescription.dimensions.width)
        }
        return candidates.max { ($0.frameRate, $0.width) < ($1.frameRate, $1.width) }?.format
    }
    
    // Helper for Tap-to-Focus
    func focus(at point: CGPoint) {
        do {
            try lockForConfiguration()
            if isFocusPointOfInterestSupported {
                focusPointOfInterest = point
                focusMode = .continuousAutoFocus
            }
            if isExposurePointOfInterestSupported {
                exposurePointOfInterest = point
                exposureMode = .continuousAutoExposure
            }
            unlockForConfiguration()
        } catch {
            print("Could not lock device for focus: \(error)")
        }
    }
}
