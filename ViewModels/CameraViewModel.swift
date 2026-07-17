//
//  CameraViewModel.swift
//  Shutter
//
//  Created by Saurabh Dhingra on 23/12/25.
//
//  Note: Most camera logic has been consolidated into CameraManager.
//  This file is kept for potential future use or additional view-specific state.
//

import Foundation
internal import AVFoundation
internal import Combine

class CameraViewModel: ObservableObject {
    @Published var cameraManager = CameraManager()

    func capture() {
        cameraManager.capture()
    }

    func toggleFlash() {
        cameraManager.cycleFlash()
    }

    func setMode(_ mode: CameraMode) {
        cameraManager.setMode(mode)
    }
}
