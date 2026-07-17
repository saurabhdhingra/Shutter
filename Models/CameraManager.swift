//
//  CameraManager.swift
//  Shutter
//
//  Created by Saurabh Dhingra on 23/12/25.
//

internal import AVFoundation
internal import Combine
import CoreImage
import CoreMotion
import Photos
import UIKit
import Vision

// MARK: - Camera Mode

enum CameraMode: String, CaseIterable {
    case timeLapse = "TIME-LAPSE"
    case sloMo = "SLO-MO"
    case cinematic = "CINEMATIC"
    case video = "VIDEO"
    case photo = "PHOTO"
    case portrait = "PORTRAIT"
    case square = "SQUARE"
    case pano = "PANO"

    var isVideoFamily: Bool {
        switch self {
        case .video, .cinematic, .sloMo, .timeLapse:
            return true
        default:
            return false
        }
    }

    var isImplemented: Bool {
        switch self {
        case .photo, .video, .square, .sloMo, .timeLapse, .portrait:
            return true
        default:
            return false
        }
    }
}

// MARK: - Camera Position

enum CameraPosition {
    case front
    case back
}

// MARK: - Aspect Ratio

enum AspectRatio: String, CaseIterable {
    case ratio4x3 = "4:3"
    case ratio16x9 = "16:9"
    case square = "Square"

    /// Long-side / short-side ratio. In portrait this is the capture window's
    /// height relative to its width.
    var aspectValue: CGFloat {
        switch self {
        case .ratio4x3: return 4.0 / 3.0
        case .ratio16x9: return 16.0 / 9.0
        case .square: return 1.0
        }
    }
}

// MARK: - Flash Mode

enum FlashMode: String {
    case off
    case auto
    case on

    var avFlashMode: AVCaptureDevice.FlashMode {
        switch self {
        case .off: return .off
        case .auto: return .auto
        case .on: return .on
        }
    }

    mutating func cycle() {
        switch self {
        case .off: self = .auto
        case .auto: self = .on
        case .on: self = .off
        }
    }
}

// MARK: - Camera Manager

class CameraManager: NSObject, ObservableObject {
    // MARK: - Published Properties

    @Published var session = AVCaptureSession()
    @Published var isSessionRunning = false
    @Published var permissionDenied = false

    // Mode & Recording
    @Published var cameraMode: CameraMode = .photo
    @Published var isRecording = false
    @Published var recordingElapsed: Int = 0

    // Camera Position
    @Published var cameraPosition: CameraPosition = .back

    // Controls
    @Published var flashMode: FlashMode = .off
    @Published var livePhotoEnabled = true
    @Published var nightModeEnabled = false
    @Published var aspectRatio: AspectRatio = .ratio4x3
    @Published var exposureBias: Float = 0.0
    @Published var showExposureSlider = false

    // Zoom
    @Published var currentZoom: CGFloat = 1.0
    @Published var minZoom: CGFloat = 1.0
    @Published var maxZoom: CGFloat = 8.0
    @Published var availableZoomPresets: [CGFloat] = [0.5, 1.0, 2.0]
    @Published var zoomDialOpen = false

    // Panorama
    @Published var panoActive = false
    @Published var panoProgress: CGFloat = 0

    // Gallery
    @Published var lastCapturedImage: UIImage?

    // MARK: - Private Properties

    private let photoOutput = AVCapturePhotoOutput()
    private let videoOutput = AVCaptureMovieFileOutput()
    private var videoDeviceInput: AVCaptureDeviceInput?
    private var audioDeviceInput: AVCaptureDeviceInput?
    private var lastZoomFactor: CGFloat = 1.0

    /// Device zoom factor that corresponds to a displayed "1×". On virtual multi-lens
    /// devices with an ultra-wide, factor 1.0 is the ultra-wide (0.5×) and the wide
    /// lens sits at the first sub-camera switch-over factor.
    private var wideLensZoomFactor: CGFloat = 1.0

    private var recordingTimer: Timer?

    // Live Photo properties
    private var livePhotoMovieURL: URL?
    private var pendingLivePhotoData: Data?

    // Portrait effect rendering
    private lazy var ciContext = CIContext()

    // Panorama capture. Keyframes and yaw tracking are touched only on panoQueue.
    private let panoQueue = DispatchQueue(label: "com.shutter.pano-frames")
    private let panoMotionManager = CMMotionManager()
    private var panoDataOutput: AVCaptureVideoDataOutput?
    private var panoKeyframes: [CGImage] = []
    private var panoKeyframeYaws: [Double] = []
    private var panoLastYaw: Double?
    private var panoYawTraveled: Double = 0

    /// Total sweep, and yaw spacing between stitch keyframes. Keyframes ~12° apart
    /// overlap by roughly two-thirds of the frame, plenty for feature registration.
    private let panoSweepDegrees: Double = 120
    private let panoKeyframeDegrees: Double = 12
    private let panoMinimumProgress: CGFloat = 0.08

    // MARK: - Initialization

    override init() {
        super.init()
        fetchLastPhoto()
    }

    // MARK: - Permissions & Setup

    func checkPermissionsAndSetup() {
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized:
            setupSession()
        case .notDetermined:
            AVCaptureDevice.requestAccess(for: .video) { granted in
                DispatchQueue.main.async {
                    if granted {
                        self.setupSession()
                    } else {
                        self.permissionDenied = true
                    }
                }
            }
        case .denied, .restricted:
            DispatchQueue.main.async {
                self.permissionDenied = true
            }
        @unknown default:
            break
        }

        // Audio permission for video recording
        switch AVCaptureDevice.authorizationStatus(for: .audio) {
        case .notDetermined:
            AVCaptureDevice.requestAccess(for: .audio) { _ in }
        default:
            break
        }
    }

    private func setupSession() {
        session.beginConfiguration()
        session.sessionPreset = .photo

        // Remove existing inputs
        session.inputs.forEach { session.removeInput($0) }

        // Add video input
        let position: AVCaptureDevice.Position = cameraPosition == .back ? .back : .front
        guard let videoDevice = bestVideoDevice(for: position),
        let videoInput = try? AVCaptureDeviceInput(device: videoDevice)
        else {
            session.commitConfiguration()
            return
        }

        if session.canAddInput(videoInput) {
            session.addInput(videoInput)
            self.videoDeviceInput = videoInput
        }

        configureDevice(videoDevice)
        updateZoomLimits(for: videoDevice)

        // Add audio input
        if let audioDevice = AVCaptureDevice.default(for: .audio),
           let audioInput = try? AVCaptureDeviceInput(device: audioDevice) {
            if session.canAddInput(audioInput) {
                session.addInput(audioInput)
                self.audioDeviceInput = audioInput
            }
        }

        // Add outputs
        if !session.outputs.contains(photoOutput) && session.canAddOutput(photoOutput) {
            session.addOutput(photoOutput)

            // Configure maximum photo dimensions to prefer high resolution without deprecated API
            if let device = videoDeviceInput?.device {
                let format = device.activeFormat

                // Prefer the maximum supported photo dimensions when available; otherwise fall back to the format description's dimensions.
                if #available(iOS 16.0, *) {
                    let supported = format.supportedMaxPhotoDimensions
                    // Choose the largest dimensions by pixel area if available; otherwise fall back to the format description dimensions
                    if let preferred = supported.max(by: { ($0.width * $0.height) < ($1.width * $1.height) }) {
                        photoOutput.maxPhotoDimensions = preferred
                    } else {
                        photoOutput.maxPhotoDimensions = format.formatDescription.dimensions
                    }
                } else {
                    // Fallback for iOS < 16: use the format description dimensions
                    photoOutput.maxPhotoDimensions = format.formatDescription.dimensions
                }
            }

        }

        configureOutputs(for: cameraMode)
        configureDepthDelivery(for: cameraMode)

        session.commitConfiguration()

        DispatchQueue.global(qos: .userInitiated).async {
            self.session.startRunning()
            DispatchQueue.main.async {
                self.isSessionRunning = true
            }
        }
    }

    private func configureDevice(_ device: AVCaptureDevice) {
        do {
            try device.lockForConfiguration()

            if device.isLowLightBoostSupported {
                device.automaticallyEnablesLowLightBoostWhenAvailable = true
            }

            if device.isFocusModeSupported(.continuousAutoFocus) {
                device.focusMode = .continuousAutoFocus
            }

            if device.isExposureModeSupported(.continuousAutoExposure) {
                device.exposureMode = .continuousAutoExposure
            }

            if device.isWhiteBalanceModeSupported(.continuousAutoWhiteBalance) {
                device.whiteBalanceMode = .continuousAutoWhiteBalance
            }

            device.unlockForConfiguration()
        } catch {
            print("Error configuring device: \(error)")
        }
    }

    /// Prefers a virtual multi-lens device for the back camera so videoZoomFactor spans
    /// the full 0.5×–8× range and AVFoundation switches sub-cameras at the ramp points.
    private func bestVideoDevice(for position: AVCaptureDevice.Position) -> AVCaptureDevice? {
        let preferredTypes: [AVCaptureDevice.DeviceType] = position == .back
            ? [.builtInTripleCamera, .builtInDualWideCamera, .builtInDualCamera, .builtInWideAngleCamera]
            : [.builtInWideAngleCamera]

        for type in preferredTypes {
            if let device = AVCaptureDevice.default(type, for: .video, position: position) {
                return device
            }
        }
        return nil
    }

    /// High-frame-rate (slo-mo) formats exist only on physical cameras, never on the
    /// virtual multi-lens device, so slo-mo runs on the physical wide-angle camera.
    private func desiredVideoDevice(for mode: CameraMode, position: AVCaptureDevice.Position) -> AVCaptureDevice? {
        if mode == .sloMo && position == .back {
            return AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back)
        }
        // Front-camera portrait needs the TrueDepth device for depth delivery
        if mode == .portrait && position == .front,
           let trueDepth = AVCaptureDevice.default(.builtInTrueDepthCamera, for: .video, position: .front) {
            return trueDepth
        }
        return bestVideoDevice(for: position)
    }

    /// Swaps the session's video input when the target mode needs a different device
    /// (entering or leaving slo-mo). Must be called between begin/commitConfiguration.
    private func reconfigureVideoInputIfNeeded(for mode: CameraMode) {
        let position: AVCaptureDevice.Position = cameraPosition == .back ? .back : .front

        guard let newDevice = desiredVideoDevice(for: mode, position: position),
              newDevice.uniqueID != videoDeviceInput?.device.uniqueID,
              let newInput = try? AVCaptureDeviceInput(device: newDevice) else { return }

        if let currentInput = videoDeviceInput {
            session.removeInput(currentInput)
        }
        if session.canAddInput(newInput) {
            session.addInput(newInput)
            videoDeviceInput = newInput
        }

        configureDevice(newDevice)
        updateZoomLimits(for: newDevice)
        setExposureBias(exposureBias)
    }

    private func updateZoomLimits(for device: AVCaptureDevice) {
        let hasUltraWide = device.constituentDevices.contains { $0.deviceType == .builtInUltraWideCamera }
        let firstSwitchOver = device.virtualDeviceSwitchOverVideoZoomFactors.first.map { CGFloat(truncating: $0) }
        wideLensZoomFactor = hasUltraWide ? (firstSwitchOver ?? 2.0) : 1.0

        let minDisplayZoom = device.minAvailableVideoZoomFactor / wideLensZoomFactor
        let maxDisplayZoom = min(device.maxAvailableVideoZoomFactor / wideLensZoomFactor, 8.0)

        // Start on the wide lens (displayed 1×) rather than the device's minimum factor
        do {
            try device.lockForConfiguration()
            device.videoZoomFactor = wideLensZoomFactor
            device.unlockForConfiguration()
        } catch {
            print("Error applying initial zoom: \(error)")
        }

        DispatchQueue.main.async {
            self.minZoom = minDisplayZoom
            self.maxZoom = maxDisplayZoom
            self.currentZoom = 1.0
            self.lastZoomFactor = 1.0

            if self.cameraPosition == .front {
                self.availableZoomPresets = [1.0]
            } else if minDisplayZoom < 0.55 {
                self.availableZoomPresets = [0.5, 1.0, 2.0]
            } else {
                self.availableZoomPresets = [1.0, 2.0]
            }
        }
    }

    // MARK: - Camera Switching

    func switchCamera() {
        guard !isRecording && !panoActive else { return }

        cameraPosition = cameraPosition == .back ? .front : .back

        session.beginConfiguration()

        if let currentInput = videoDeviceInput {
            session.removeInput(currentInput)
        }

        let position: AVCaptureDevice.Position = cameraPosition == .back ? .back : .front
        guard let videoDevice = desiredVideoDevice(for: cameraMode, position: position),
        let videoInput = try? AVCaptureDeviceInput(device: videoDevice)
        else {
            session.commitConfiguration()
            return
        }

        if session.canAddInput(videoInput) {
            session.addInput(videoInput)
            self.videoDeviceInput = videoInput
        }

        configureDevice(videoDevice)
        updateZoomLimits(for: videoDevice)

        // Re-apply exposure bias
        setExposureBias(exposureBias)

        // The fresh input starts on a default format, so slo-mo must be re-applied
        if cameraMode == .sloMo {
            configureSloMoCapture()
        }

        configureDepthDelivery(for: cameraMode)

        session.commitConfiguration()
    }

    // MARK: - Output Configuration

    /// Live Photo capture and movie recording are mutually exclusive: a connected
    /// AVCaptureMovieFileOutput disables Live Photo support. The movie output is
    /// therefore attached only in video-family modes.
    /// Must be called between begin/commitConfiguration.
    private func configureOutputs(for mode: CameraMode) {
        if mode.isVideoFamily {
            if !session.outputs.contains(videoOutput) && session.canAddOutput(videoOutput) {
                session.addOutput(videoOutput)
            }
        } else {
            if session.outputs.contains(videoOutput) {
                session.removeOutput(videoOutput)
            }
            if photoOutput.isLivePhotoCaptureSupported {
                photoOutput.isLivePhotoCaptureEnabled = true
            }
        }
    }

    /// Depth (and person matte) delivery powers Portrait mode's background blur.
    /// Support depends on the connected device and session preset, so this must run
    /// after both are configured, within begin/commitConfiguration.
    private func configureDepthDelivery(for mode: CameraMode) {
        let wantsDepth = mode == .portrait
        photoOutput.isDepthDataDeliveryEnabled = wantsDepth && photoOutput.isDepthDataDeliverySupported
        photoOutput.isPortraitEffectsMatteDeliveryEnabled = wantsDepth && photoOutput.isPortraitEffectsMatteDeliverySupported
    }

    // MARK: - Mode Switching

    func setMode(_ mode: CameraMode) {
        guard !isRecording && !panoActive else { return }
        guard cameraMode != mode else { return }

        let previousMode = cameraMode
        cameraMode = mode

        // Handle Square mode aspect ratio coupling
        if mode == .square {
            aspectRatio = .square
        } else if previousMode == .square {
            aspectRatio = .ratio4x3
        }

        // Configure session for mode
        DispatchQueue.global(qos: .userInitiated).async {
            self.session.beginConfiguration()

            self.reconfigureVideoInputIfNeeded(for: mode)
            self.configureOutputs(for: mode)

            switch mode {
            case .photo, .portrait, .square, .pano:
                self.restoreNormalFrameRate()
                if self.session.canSetSessionPreset(.photo) {
                    self.session.sessionPreset = .photo
                }

            case .video, .cinematic, .timeLapse:
                self.restoreNormalFrameRate()
                if self.session.canSetSessionPreset(.hd1920x1080) {
                    self.session.sessionPreset = .hd1920x1080
                }

            case .sloMo:
                self.configureSloMoCapture()
            }

            self.configureDepthDelivery(for: mode)

            self.session.commitConfiguration()
        }
    }

    // MARK: - Slo-Mo Configuration

    private func configureSloMoCapture() {
        guard let device = videoDeviceInput?.device else { return }

        guard let sloMoFormat = device.findBestSloMoFormat() else {
            // No high-frame-rate format on this camera: record a normal video
            if session.canSetSessionPreset(.hd1920x1080) {
                session.sessionPreset = .hd1920x1080
            }
            return
        }

        // An explicit resolution preset would override the custom format when the
        // configuration commits, so the session must defer to the device's format
        session.sessionPreset = .inputPriority

        do {
            try device.lockForConfiguration()
            device.activeFormat = sloMoFormat

            // Lock to the format's highest frame rate
            if let maxRange = sloMoFormat.videoSupportedFrameRateRanges.max(by: { $0.maxFrameRate < $1.maxFrameRate }) {
                let frameDuration = CMTimeMake(value: 1, timescale: Int32(maxRange.maxFrameRate))
                device.activeVideoMinFrameDuration = frameDuration
                device.activeVideoMaxFrameDuration = frameDuration
            }

            device.unlockForConfiguration()
        } catch {
            print("Error configuring slo-mo: \(error)")
        }
    }

    private func restoreNormalFrameRate() {
        guard let device = videoDeviceInput?.device else { return }

        do {
            try device.lockForConfiguration()

            // Reset to default frame rate
            if let range = device.activeFormat.videoSupportedFrameRateRanges.first {
                device.activeVideoMinFrameDuration = CMTimeMake(value: 1, timescale: 30)
                device.activeVideoMaxFrameDuration = CMTimeMake(value: 1, timescale: 30)
            }

            device.unlockForConfiguration()
        } catch {
            print("Error restoring frame rate: \(error)")
        }
    }

    // MARK: - Zoom Control

    /// Sets zoom in displayed units (0.5×–8×). Pass `ramped: true` for preset jumps
    /// so the device ramps over ~0.28s instead of cutting.
    func setZoom(_ factor: CGFloat, ramped: Bool = false) {
        guard let device = videoDeviceInput?.device else { return }

        let displayZoom = max(minZoom, min(factor, maxZoom))
        let deviceZoom = displayZoom * wideLensZoomFactor

        do {
            try device.lockForConfiguration()
            if ramped, device.videoZoomFactor != deviceZoom {
                // Ramp rate is in doublings per second, so this lasts ~0.28s
                let rate = Float(abs(log2(deviceZoom / device.videoZoomFactor)) / 0.28)
                device.ramp(toVideoZoomFactor: deviceZoom, withRate: rate)
            } else {
                device.videoZoomFactor = deviceZoom
            }
            device.unlockForConfiguration()

            DispatchQueue.main.async {
                self.currentZoom = displayZoom
                self.lastZoomFactor = displayZoom
            }
        } catch {
            print("Error setting zoom: \(error)")
        }
    }

    func handlePinchZoom(scale: CGFloat) {
        let newZoom = lastZoomFactor * scale
        setZoom(newZoom)
    }

    func finishPinchZoom() {
        lastZoomFactor = currentZoom
    }

    // MARK: - Focus

    func focus(at point: CGPoint) {
        guard let device = videoDeviceInput?.device else { return }

        do {
            try device.lockForConfiguration()

            if device.isFocusPointOfInterestSupported {
                device.focusPointOfInterest = point
                device.focusMode = .autoFocus
            }

            if device.isExposurePointOfInterestSupported {
                device.exposurePointOfInterest = point
                device.exposureMode = .autoExpose
            }

            device.unlockForConfiguration()
        } catch {
            print("Error setting focus: \(error)")
        }
    }

    // MARK: - Flash

    func cycleFlash() {
        flashMode.cycle()
    }

    // MARK: - Exposure

    func setExposureBias(_ value: Float) {
        guard let device = videoDeviceInput?.device else { return }

        let clampedValue = max(device.minExposureTargetBias, min(value, device.maxExposureTargetBias))

        do {
            try device.lockForConfiguration()
            device.setExposureTargetBias(clampedValue, completionHandler: nil)
            device.unlockForConfiguration()

            DispatchQueue.main.async {
                self.exposureBias = clampedValue
            }
        } catch {
            print("Error setting exposure: \(error)")
        }
    }

    func toggleExposureSlider() {
        showExposureSlider.toggle()
    }

    // MARK: - Aspect Ratio

    func cycleAspectRatio() {
        guard cameraMode != .square else { return }

        switch aspectRatio {
        case .ratio4x3:
            aspectRatio = .ratio16x9
        case .ratio16x9:
            aspectRatio = .ratio4x3
        case .square:
            aspectRatio = .ratio4x3
        }
    }

    // MARK: - Live Photo

    var isLivePhotoSupported: Bool {
        photoOutput.isLivePhotoCaptureSupported
    }

    func toggleLivePhoto() {
        livePhotoEnabled.toggle()
    }

    // MARK: - Night Mode

    func toggleNightMode() {
        nightModeEnabled.toggle()

        // Apply longer exposure if night mode is enabled
        guard let device = videoDeviceInput?.device else { return }

        do {
            try device.lockForConfiguration()

            if nightModeEnabled {
                // Slight exposure boost for night mode
                let targetBias = min(exposureBias + 0.5, device.maxExposureTargetBias)
                device.setExposureTargetBias(targetBias, completionHandler: nil)
            } else {
                device.setExposureTargetBias(exposureBias, completionHandler: nil)
            }

            device.unlockForConfiguration()
        } catch {
            print("Error toggling night mode: \(error)")
        }
    }

    // MARK: - Photo Capture

    func capturePhoto() {
        let settings = AVCapturePhotoSettings()

        // Flash mode (only for back camera)
        if cameraPosition == .back {
            settings.flashMode = flashMode.avFlashMode
        }

        // Portrait: request depth (and the person matte when available) for the blur
        if cameraMode == .portrait && photoOutput.isDepthDataDeliveryEnabled {
            settings.isDepthDataDeliveryEnabled = true
            settings.isPortraitEffectsMatteDeliveryEnabled = photoOutput.isPortraitEffectsMatteDeliveryEnabled
        }

        // Live Photo - store the URL for later use in delegate (not in Portrait,
        // which captures a processed still)
        if livePhotoEnabled && cameraMode != .portrait && photoOutput.isLivePhotoCaptureEnabled {
            let movieURL = FileManager.default.temporaryDirectory
                .appendingPathComponent("LivePhoto-\(UUID().uuidString)")
                .appendingPathExtension("mov")
            settings.livePhotoMovieFileURL = movieURL
            livePhotoMovieURL = movieURL
        } else {
            livePhotoMovieURL = nil
        }

        pendingLivePhotoData = nil
        photoOutput.capturePhoto(with: settings, delegate: self)
    }

    // MARK: - Video Recording

    func startRecording() {
        guard !isRecording else { return }
        startVideoRecording()
    }

    func stopRecording() {
        stopVideoRecording()
    }

    private func startVideoRecording() {
        guard let connection = videoOutput.connection(with: .video),
              connection.isActive else {
            print("Video output connection is not active")
            return
        }

        let outputPath = NSTemporaryDirectory() + "output-\(UUID().uuidString).mov"
        let outputURL = URL(fileURLWithPath: outputPath)

        videoOutput.startRecording(to: outputURL, recordingDelegate: self)

        DispatchQueue.main.async {
            self.isRecording = true
            self.recordingElapsed = 0
            self.startRecordingTimer()
        }
    }

    private func stopVideoRecording() {
        if videoOutput.isRecording {
            videoOutput.stopRecording()
        }
        stopRecordingTimer()
    }

    private func startRecordingTimer() {
        recordingTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            DispatchQueue.main.async {
                self?.recordingElapsed += 1
            }
        }
    }

    private func stopRecordingTimer() {
        recordingTimer?.invalidate()
        recordingTimer = nil
    }

    private func saveVideoToLibrary(_ url: URL) {
        PHPhotoLibrary.shared().performChanges {
            PHAssetChangeRequest.creationRequestForAssetFromVideo(atFileURL: url)
        } completionHandler: { [weak self] success, error in
            if success {
                try? FileManager.default.removeItem(at: url)
                self?.fetchLastPhoto()
            } else if let error = error {
                print("Error saving video: \(error)")
            }
        }
    }

    // MARK: - Retiming (Slo-Mo & Time-Lapse)

    /// Retimes a finished recording according to the capture mode, then saves it.
    /// AVCaptureMovieFileOutput writes real-time timestamps, so slo-mo and
    /// time-lapse both come out of it as normal-speed videos until retimed.
    private func processRecordedVideo(at url: URL) {
        let mode = cameraMode

        Task {
            do {
                let retimedURL: URL
                switch mode {
                case .sloMo:
                    retimedURL = try await retimeSloMo(at: url)
                case .timeLapse:
                    retimedURL = try await retimeTimeLapse(at: url)
                default:
                    retimedURL = url
                }

                if retimedURL != url {
                    try? FileManager.default.removeItem(at: url)
                }
                saveVideoToLibrary(retimedURL)
            } catch {
                print("Error retiming video, saving original: \(error)")
                saveVideoToLibrary(url)
            }
        }
    }

    /// Stretches the timeline by captureFPS/30 so a high-frame-rate recording
    /// becomes actual slow motion at 30fps playback.
    private func retimeSloMo(at url: URL) async throws -> URL {
        let asset = AVURLAsset(url: url)

        guard let videoTrack = try await asset.loadTracks(withMediaType: .video).first else {
            throw NSError(domain: "Shutter", code: 1, userInfo: [NSLocalizedDescriptionKey: "Recording has no video track"])
        }

        let frameRate = try await videoTrack.load(.nominalFrameRate)
        let slowFactor = Float64(frameRate) / 30.0
        guard slowFactor > 1 else {
            // Captured at normal speed (no high-FPS format was available)
            return url
        }

        return try await exportRetimed(asset, durationMultiplier: slowFactor, includeAudio: true, outputFrameRate: nil)
    }

    /// Compresses the timeline by a speed factor adapted to the recording length,
    /// then resamples to 30fps. Audio is dropped — time-lapses are silent.
    private func retimeTimeLapse(at url: URL) async throws -> URL {
        let asset = AVURLAsset(url: url)
        let duration = try await asset.load(.duration)
        let speedFactor = timeLapseSpeedFactor(forRecordingDuration: duration.seconds)

        return try await exportRetimed(asset, durationMultiplier: 1.0 / speedFactor, includeAudio: false, outputFrameRate: 30)
    }

    /// Picks the compression so the output lands near a fixed target length,
    /// like Apple's adaptive time-lapse: short recordings compress gently,
    /// long ones aggressively.
    private func timeLapseSpeedFactor(forRecordingDuration duration: Float64) -> Float64 {
        let targetOutputDuration: Float64 = 20
        let minSpeedFactor: Float64 = 5
        let maxSpeedFactor: Float64 = 60

        return min(max(duration / targetOutputDuration, minSpeedFactor), maxSpeedFactor)
    }

    /// Exports the asset with its duration scaled by `durationMultiplier`.
    /// Pass `outputFrameRate` for extreme speed-ups so frames are decimated to a
    /// playable rate instead of producing an impossible-fps stream.
    private func exportRetimed(
        _ asset: AVURLAsset,
        durationMultiplier: Float64,
        includeAudio: Bool,
        outputFrameRate: Int32?
    ) async throws -> URL {
        guard let videoTrack = try await asset.loadTracks(withMediaType: .video).first else {
            throw NSError(domain: "Shutter", code: 1, userInfo: [NSLocalizedDescriptionKey: "Recording has no video track"])
        }

        let duration = try await asset.load(.duration)
        let transform = try await videoTrack.load(.preferredTransform)
        let fullRange = CMTimeRange(start: .zero, duration: duration)
        let composition = AVMutableComposition()

        guard let compositionVideo = composition.addMutableTrack(withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid) else {
            throw NSError(domain: "Shutter", code: 2, userInfo: [NSLocalizedDescriptionKey: "Could not create composition track"])
        }
        try compositionVideo.insertTimeRange(fullRange, of: videoTrack, at: .zero)
        compositionVideo.preferredTransform = transform

        if includeAudio,
           let audioTrack = try await asset.loadTracks(withMediaType: .audio).first,
           let compositionAudio = composition.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid) {
            try compositionAudio.insertTimeRange(fullRange, of: audioTrack, at: .zero)
        }

        composition.scaleTimeRange(fullRange, toDuration: CMTimeMultiplyByFloat64(duration, multiplier: durationMultiplier))

        guard let export = AVAssetExportSession(asset: composition, presetName: AVAssetExportPresetHighestQuality) else {
            throw NSError(domain: "Shutter", code: 3, userInfo: [NSLocalizedDescriptionKey: "Could not create export session"])
        }

        if let outputFrameRate {
            let naturalSize = try await videoTrack.load(.naturalSize)
            let transformedRect = CGRect(origin: .zero, size: naturalSize).applying(transform)

            let videoComposition = AVMutableVideoComposition()
            videoComposition.frameDuration = CMTimeMake(value: 1, timescale: outputFrameRate)
            videoComposition.renderSize = CGSize(width: abs(transformedRect.width), height: abs(transformedRect.height))

            let instruction = AVMutableVideoCompositionInstruction()
            instruction.timeRange = CMTimeRange(start: .zero, duration: composition.duration)
            let layerInstruction = AVMutableVideoCompositionLayerInstruction(assetTrack: compositionVideo)
            layerInstruction.setTransform(transform, at: .zero)
            instruction.layerInstructions = [layerInstruction]
            videoComposition.instructions = [instruction]

            export.videoComposition = videoComposition
        }

        let outputURL = URL(fileURLWithPath: NSTemporaryDirectory() + "retimed-\(UUID().uuidString).mov")
        try await export.export(to: outputURL, as: .mov)
        return outputURL
    }

    // MARK: - Panorama

    /// Starts a sweep: locks exposure so strips match at the seams, attaches a frame
    /// tap, and begins tracking device yaw. Progress is driven by real rotation
    /// across `panoSweepDegrees`.
    func startPanorama() {
        guard !panoActive, videoDeviceInput != nil else { return }

        panoKeyframes = []
        panoKeyframeYaws = []
        panoLastYaw = nil
        panoYawTraveled = 0
        panoProgress = 0

        setPanoExposureLock(true)
        attachPanoOutput()

        panoMotionManager.deviceMotionUpdateInterval = 1.0 / 60.0
        panoMotionManager.startDeviceMotionUpdates()

        panoActive = true
    }

    /// Ends the sweep (early stop or auto-finish) and stitches the captured strips.
    /// Sweeps shorter than `panoMinimumProgress` are discarded.
    func finishPanorama() {
        guard panoActive else { return }
        panoActive = false

        let progress = panoProgress
        panoMotionManager.stopDeviceMotionUpdates()
        detachPanoOutput()
        setPanoExposureLock(false)

        // Hop to the frame queue so in-flight callbacks finish before reading frames
        panoQueue.async { [weak self] in
            guard let self else { return }
            let keyframes = self.panoKeyframes
            let yaws = self.panoKeyframeYaws
            self.panoKeyframes = []
            self.panoKeyframeYaws = []

            guard progress > self.panoMinimumProgress,
                  keyframes.count > 1,
                  let panorama = self.stitchPanorama(keyframes: keyframes, yawDegrees: yaws),
                  let data = panorama.jpegData(compressionQuality: 0.95) else {
                DispatchQueue.main.async { self.panoProgress = 0 }
                return
            }

            DispatchQueue.main.async {
                self.lastCapturedImage = panorama
                self.panoProgress = 0
            }
            self.savePhotoToLibrary(photoData: data, livePhotoMovieURL: nil)
        }
    }

    /// Locked exposure/white balance keeps seams consistent mid-sweep
    private func setPanoExposureLock(_ locked: Bool) {
        guard let device = videoDeviceInput?.device else { return }

        guard locked else {
            configureDevice(device)  // restores continuous auto modes
            return
        }

        do {
            try device.lockForConfiguration()
            if device.isExposureModeSupported(.locked) {
                device.exposureMode = .locked
            }
            if device.isWhiteBalanceModeSupported(.locked) {
                device.whiteBalanceMode = .locked
            }
            device.unlockForConfiguration()
        } catch {
            print("Error locking exposure for pano: \(error)")
        }
    }

    private func attachPanoOutput() {
        let output = AVCaptureVideoDataOutput()
        output.videoSettings = [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA]
        output.alwaysDiscardsLateVideoFrames = true
        output.setSampleBufferDelegate(self, queue: panoQueue)

        session.beginConfiguration()
        if session.canAddOutput(output) {
            session.addOutput(output)
            panoDataOutput = output
        }
        if let connection = output.connection(with: .video), connection.isVideoRotationAngleSupported(90) {
            connection.videoRotationAngle = 90  // deliver portrait-oriented buffers
        }
        session.commitConfiguration()
    }

    private func detachPanoOutput() {
        guard let output = panoDataOutput else { return }
        session.beginConfiguration()
        session.removeOutput(output)
        session.commitConfiguration()
        panoDataOutput = nil
    }

    // MARK: - Panorama Stitching

    private struct PanoPlacement {
        let image: CGImage
        let origin: CGPoint
    }

    /// Stitches overlapping keyframes into one panorama. Each consecutive pair is
    /// aligned by Vision feature registration (with the motion-predicted offset as
    /// sanity check and fallback), then composited with feathered overlaps so the
    /// seams cross-blend instead of cutting hard.
    private func stitchPanorama(keyframes: [CGImage], yawDegrees: [Double]) -> UIImage? {
        guard let first = keyframes.first,
              keyframes.count == yawDegrees.count,
              let device = videoDeviceInput?.device else { return nil }

        let frameWidth = CGFloat(first.width)
        let frameHeight = CGFloat(first.height)

        // videoFieldOfView spans the sensor's long side (the frame height in
        // portrait); scale it down to the frame width to get px per degree of pan
        let fieldOfView = Double(device.activeFormat.videoFieldOfView)
        guard fieldOfView > 0 else { return nil }
        let horizontalFOV = fieldOfView * Double(frameWidth / frameHeight)
        let pixelsPerDegree = frameWidth / CGFloat(horizontalFOV)

        // Place every frame relative to the previous one
        var placements = [PanoPlacement(image: first, origin: .zero)]
        var x: CGFloat = 0
        var y: CGFloat = 0

        for i in 1..<keyframes.count {
            let predictedDX = CGFloat(yawDegrees[i] - yawDegrees[i - 1]) * pixelsPerDegree

            var dx = predictedDX
            var dy: CGFloat = 0
            if let measured = registrationOffset(from: keyframes[i - 1], to: keyframes[i]),
               measured.x > predictedDX * 0.25,
               measured.x < predictedDX * 1.75,
               abs(measured.y) < frameHeight * 0.12 {
                dx = measured.x
                dy = measured.y
            }

            x += dx
            y += dy
            placements.append(PanoPlacement(image: keyframes[i], origin: CGPoint(x: x, y: y)))
        }

        // Canvas tall enough for vertical drift; frames drawn left to right with
        // a feathered leading edge wherever they overlap the previous frame
        let minY = placements.map(\.origin.y).min() ?? 0
        let maxY = placements.map(\.origin.y).max() ?? 0
        let canvasWidth = (placements.last?.origin.x ?? 0) + frameWidth
        let canvasHeight = frameHeight + (maxY - minY)

        let format = UIGraphicsImageRendererFormat()
        format.scale = 1

        let stitched = UIGraphicsImageRenderer(size: CGSize(width: canvasWidth, height: canvasHeight), format: format).image { _ in
            var previousRight: CGFloat = 0

            for (index, placement) in placements.enumerated() {
                let drawOrigin = CGPoint(x: placement.origin.x, y: placement.origin.y - minY)
                let overlap = previousRight - placement.origin.x

                if index > 0, overlap > 1,
                   let feathered = featheredImage(placement.image, featherWidth: min(overlap * 0.5, 300)) {
                    UIImage(cgImage: feathered).draw(at: drawOrigin)
                } else {
                    UIImage(cgImage: placement.image).draw(at: drawOrigin)
                }
                previousRight = placement.origin.x + frameWidth
            }
        }

        // Crop to the vertical band covered by every frame, trimming drift edges
        let commonHeight = frameHeight - (maxY - minY)
        guard commonHeight > frameHeight * 0.5, let stitchedCG = stitched.cgImage else { return nil }

        let cropRect = CGRect(x: 0, y: maxY - minY, width: canvasWidth, height: commonHeight)
        guard let cropped = stitchedCG.cropping(to: cropRect) else { return nil }

        return UIImage(cgImage: cropped)
    }

    /// Pixel offset of `image` relative to `reference`, from Vision feature
    /// alignment. Vision's y axis points up, so ty is flipped into UIKit space.
    private func registrationOffset(from reference: CGImage, to image: CGImage) -> CGPoint? {
        let request = VNTranslationalImageRegistrationRequest(targetedCGImage: image, options: [:])
        let handler = VNImageRequestHandler(cgImage: reference, options: [:])

        do {
            try handler.perform([request])
        } catch {
            print("Pano registration failed: \(error)")
            return nil
        }

        guard let observation = request.results?.first as? VNImageTranslationAlignmentObservation else { return nil }
        let transform = observation.alignmentTransform
        return CGPoint(x: transform.tx, y: -transform.ty)
    }

    /// Copy of the frame whose left edge fades in over `featherWidth` pixels, so an
    /// overlapping frame cross-blends with the one beneath instead of hard-cutting
    private func featheredImage(_ image: CGImage, featherWidth: CGFloat) -> CGImage? {
        let extent = CGRect(x: 0, y: 0, width: CGFloat(image.width), height: CGFloat(image.height))

        guard let mask = CIFilter(name: "CISmoothLinearGradient", parameters: [
            "inputPoint0": CIVector(x: 0, y: 0),
            "inputPoint1": CIVector(x: max(featherWidth, 1), y: 0),
            "inputColor0": CIColor(red: 1, green: 1, blue: 1, alpha: 0),
            "inputColor1": CIColor(red: 1, green: 1, blue: 1, alpha: 1)
        ])?.outputImage?.cropped(to: extent) else { return nil }

        let blended = CIImage(cgImage: image).applyingFilter("CIBlendWithAlphaMask", parameters: [
            kCIInputBackgroundImageKey: CIImage.empty(),
            kCIInputMaskImageKey: mask
        ])

        return ciContext.createCGImage(blended, from: extent)
    }

    // MARK: - Gallery

    func fetchLastPhoto() {
        let fetchOptions = PHFetchOptions()
        fetchOptions.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: false)]
        fetchOptions.fetchLimit = 1

        let assets = PHAsset.fetchAssets(with: .image, options: fetchOptions)

        guard let asset = assets.firstObject else { return }

        let imageManager = PHImageManager.default()
        let targetSize = CGSize(width: 200, height: 200)
        let options = PHImageRequestOptions()
        options.deliveryMode = .highQualityFormat
        options.isSynchronous = false

        imageManager.requestImage(for: asset, targetSize: targetSize, contentMode: .aspectFill, options: options) { [weak self] image, _ in
            DispatchQueue.main.async {
                self?.lastCapturedImage = image
            }
        }
    }

    func openGallery() {
        // This would typically trigger a sheet/navigation to PHPickerViewController
        // For now, just a placeholder - the view layer will handle this
    }

    // MARK: - Capture Action

    func capture() {
        if cameraMode == .pano {
            if panoActive {
                finishPanorama()
            } else {
                startPanorama()
            }
        } else if cameraMode.isVideoFamily {
            if isRecording {
                stopRecording()
            } else {
                startRecording()
            }
        } else {
            capturePhoto()
        }
    }
}

// MARK: - Photo Capture Delegate

extension CameraManager: AVCapturePhotoCaptureDelegate {
    func photoOutput(
        _ output: AVCapturePhotoOutput,
        didFinishProcessingPhoto photo: AVCapturePhoto,
        error: Error?
    ) {
        if let error = error {
            print("Error capturing photo: \(error)")
            return
        }

        guard let data = photo.fileDataRepresentation(),
              var image = UIImage(data: data) else { return }

        // Live Photo: save the original data and wait for the movie to finish.
        // Cropping would re-encode the still and strip the asset identifier that
        // pairs it with its motion clip, downgrading it to a normal photo — so
        // Live Photos are saved at the full sensor frame.
        if livePhotoMovieURL != nil {
            DispatchQueue.main.async {
                self.lastCapturedImage = image
            }
            pendingLivePhotoData = data
            return
        }

        // Portrait: composite the depth-based background blur
        if cameraMode == .portrait, let portraitImage = applyPortraitEffect(to: image, from: photo) {
            image = portraitImage
        }

        // Crop to selected aspect ratio
        if let croppedImage = cropImage(image, to: aspectRatio) {
            image = croppedImage
        }

        // Convert cropped image back to data for saving
        guard let croppedData = image.jpegData(compressionQuality: 0.95) else { return }

        // Update thumbnail immediately
        DispatchQueue.main.async {
            self.lastCapturedImage = image
        }

        // Save regular photo to library
        savePhotoToLibrary(photoData: croppedData, livePhotoMovieURL: nil)
    }

    func photoOutput(
        _ output: AVCapturePhotoOutput,
        didFinishProcessingLivePhotoToMovieFileAt outputFileURL: URL,
        duration: CMTime,
        photoDisplayTime: CMTime,
        resolvedSettings: AVCaptureResolvedPhotoSettings,
        error: Error?
    ) {
        if let error = error {
            print("Error processing Live Photo movie: \(error)")
            // Fall back to saving just the photo
            if let photoData = pendingLivePhotoData {
                savePhotoToLibrary(photoData: photoData, livePhotoMovieURL: nil)
            }
            pendingLivePhotoData = nil
            livePhotoMovieURL = nil
            return
        }

        // Save Live Photo with both photo and movie
        if let photoData = pendingLivePhotoData {
            savePhotoToLibrary(photoData: photoData, livePhotoMovieURL: outputFileURL)
        }

        pendingLivePhotoData = nil
        livePhotoMovieURL = nil
    }

    private func savePhotoToLibrary(photoData: Data, livePhotoMovieURL: URL?) {
        PHPhotoLibrary.shared().performChanges {
            let request = PHAssetCreationRequest.forAsset()
            request.addResource(with: .photo, data: photoData, options: nil)

            // Add Live Photo movie if available
            if let movieURL = livePhotoMovieURL {
                let movieOptions = PHAssetResourceCreationOptions()
                movieOptions.shouldMoveFile = true
                request.addResource(with: .pairedVideo, fileURL: movieURL, options: movieOptions)
            }
        } completionHandler: { [weak self] success, error in
            if success {
                self?.fetchLastPhoto()
            } else if let error = error {
                print("Error saving photo: \(error)")
            }

            // Clean up movie file if it wasn't moved
            if let movieURL = livePhotoMovieURL {
                try? FileManager.default.removeItem(at: movieURL)
            }
        }
    }

    /// Crops a captured image to the region shown inside the aspect-ratio window of
    /// the full-screen (aspect-fill) preview, so the saved photo matches what the
    /// letterbox window displayed.
    private func cropImage(_ image: UIImage, to aspectRatio: AspectRatio) -> UIImage? {
        guard let cgImage = image.cgImage else { return nil }

        let screen = UIScreen.main.bounds

        // How the oriented (portrait) image is displayed by aspect-fill
        let fillScale = max(screen.width / image.size.width, screen.height / image.size.height)
        let displayedWidth = image.size.width * fillScale
        let displayedHeight = image.size.height * fillScale

        // Capture window on screen: full width, height set by the aspect ratio
        let windowHeight = min(screen.width * aspectRatio.aspectValue, screen.height)

        // Fraction of the image that falls inside the window
        let visibleWidthFraction = min(screen.width / displayedWidth, 1)
        let visibleHeightFraction = min(windowHeight / displayedHeight, 1)

        // The crop is centered, so oriented-space fractions map to the raw bitmap
        // by swapping axes when the orientation is rotated 90°
        let isRotated: Bool
        switch image.imageOrientation {
        case .left, .right, .leftMirrored, .rightMirrored: isRotated = true
        default: isRotated = false
        }

        let rawWidth = CGFloat(cgImage.width)
        let rawHeight = CGFloat(cgImage.height)
        let cropWidth = rawWidth * (isRotated ? visibleHeightFraction : visibleWidthFraction)
        let cropHeight = rawHeight * (isRotated ? visibleWidthFraction : visibleHeightFraction)

        let cropRect = CGRect(
            x: (rawWidth - cropWidth) / 2,
            y: (rawHeight - cropHeight) / 2,
            width: cropWidth,
            height: cropHeight
        )

        guard let croppedCGImage = cgImage.cropping(to: cropRect) else { return nil }

        return UIImage(
            cgImage: croppedCGImage,
            scale: image.scale,
            orientation: image.imageOrientation
        )
    }

    // MARK: - Portrait Effect

    /// Composites a depth-based background blur: the person matte (or a normalized
    /// disparity map when no person is detected) keeps the subject sharp while the
    /// background gets a gaussian blur. Returns nil when the capture carries no
    /// depth information, in which case the photo saves unprocessed.
    private func applyPortraitEffect(to image: UIImage, from photo: AVCapturePhoto) -> UIImage? {
        guard let cgImage = image.cgImage else { return nil }
        let base = CIImage(cgImage: cgImage)

        let mask: CIImage
        if let matte = photo.portraitEffectsMatte {
            mask = CIImage(cvPixelBuffer: matte.mattingImage)
        } else if let depthData = photo.depthData,
                  let disparity = normalizedDisparityImage(from: depthData) {
            mask = disparity
        } else {
            return nil
        }

        // Depth buffers are low-resolution; scale the mask up to the photo
        let scaledMask = mask.transformed(by: CGAffineTransform(
            scaleX: base.extent.width / mask.extent.width,
            y: base.extent.height / mask.extent.height
        ))

        // Clamp before blurring so edges don't darken, then crop back
        let blurRadius = base.extent.width / 90
        let blurredBackground = base
            .clampedToExtent()
            .applyingFilter("CIGaussianBlur", parameters: [kCIInputRadiusKey: blurRadius])
            .cropped(to: base.extent)

        let composite = base.applyingFilter("CIBlendWithMask", parameters: [
            kCIInputBackgroundImageKey: blurredBackground,
            kCIInputMaskImageKey: scaledMask
        ])

        guard let output = ciContext.createCGImage(composite, from: base.extent) else { return nil }

        return UIImage(cgImage: output, scale: image.scale, orientation: image.imageOrientation)
    }

    /// Disparity normalized to 0–1 (near = white) for use as a blend mask
    private func normalizedDisparityImage(from depthData: AVDepthData) -> CIImage? {
        let disparityData = depthData.converting(toDepthDataType: kCVPixelFormatType_DisparityFloat32)
        let map = disparityData.depthDataMap

        CVPixelBufferLockBaseAddress(map, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(map, .readOnly) }

        guard let baseAddress = CVPixelBufferGetBaseAddress(map) else { return nil }
        let width = CVPixelBufferGetWidth(map)
        let height = CVPixelBufferGetHeight(map)
        let rowBytes = CVPixelBufferGetBytesPerRow(map)

        var minValue = Float.greatestFiniteMagnitude
        var maxValue = -Float.greatestFiniteMagnitude
        for y in 0..<height {
            let row = baseAddress.advanced(by: y * rowBytes).assumingMemoryBound(to: Float.self)
            for x in 0..<width where row[x].isFinite {
                minValue = min(minValue, row[x])
                maxValue = max(maxValue, row[x])
            }
        }
        guard maxValue > minValue else { return nil }

        let scale = CGFloat(1 / (maxValue - minValue))
        let bias = CGFloat(-minValue) * scale

        return CIImage(cvPixelBuffer: map).applyingFilter("CIColorMatrix", parameters: [
            "inputRVector": CIVector(x: scale, y: 0, z: 0, w: 0),
            "inputGVector": CIVector(x: 0, y: scale, z: 0, w: 0),
            "inputBVector": CIVector(x: 0, y: 0, z: scale, w: 0),
            "inputBiasVector": CIVector(x: bias, y: bias, z: bias, w: 0)
        ])
    }
}

// MARK: - Panorama Frame Delegate

extension CameraManager: AVCaptureVideoDataOutputSampleBufferDelegate {
    func captureOutput(
        _ output: AVCaptureOutput,
        didOutput sampleBuffer: CMSampleBuffer,
        from connection: AVCaptureConnection
    ) {
        guard panoActive,
              let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer),
              let yaw = panoMotionManager.deviceMotion?.attitude.yaw else { return }

        // Panning right rotates the device clockwise (seen from above), which
        // decreases yaw; wrong-direction motion never rewinds captured progress
        if let lastYaw = panoLastYaw {
            panoYawTraveled = max(0, panoYawTraveled + shortestAngle(lastYaw - yaw))
        }
        panoLastYaw = yaw

        let sweepRadians = panoSweepDegrees * .pi / 180
        let progress = min(CGFloat(panoYawTraveled / sweepRadians), 1)

        // Grab a full keyframe every `panoKeyframeDegrees` of pan; consecutive
        // keyframes overlap heavily, which is what the stitcher registers against
        let traveledDegrees = panoYawTraveled * 180 / .pi
        if traveledDegrees >= Double(panoKeyframes.count) * panoKeyframeDegrees {
            let frame = CIImage(cvPixelBuffer: pixelBuffer)
            if let keyframe = ciContext.createCGImage(frame, from: frame.extent) {
                panoKeyframes.append(keyframe)
                panoKeyframeYaws.append(traveledDegrees)
            }
        }

        DispatchQueue.main.async {
            guard self.panoActive else { return }
            self.panoProgress = progress
            if progress >= 1 {
                self.finishPanorama()
            }
        }
    }

    private func shortestAngle(_ angle: Double) -> Double {
        var wrapped = angle.truncatingRemainder(dividingBy: 2 * .pi)
        if wrapped > .pi { wrapped -= 2 * .pi }
        if wrapped < -.pi { wrapped += 2 * .pi }
        return wrapped
    }
}

// MARK: - Video Recording Delegate

extension CameraManager: AVCaptureFileOutputRecordingDelegate {
    func fileOutput(
        _ output: AVCaptureFileOutput,
        didFinishRecordingTo outputFileURL: URL,
        from connections: [AVCaptureConnection],
        error: Error?
    ) {
        DispatchQueue.main.async {
            self.isRecording = false
            self.recordingElapsed = 0
        }

        if let error = error {
            print("Error recording video: \(error)")
            return
        }

        processRecordedVideo(at: outputFileURL)
    }
}

