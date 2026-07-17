# Shutter — Architecture & Technical Documentation

This document explains how the app is put together and, in detail, how each capture
pipeline works. The intended reader is a developer touching the code for the first time.
For a step-by-step implementation walkthrough of Portrait, Panorama, Time-Lapse, and
Slo-Mo, see [`CAPTURE_MODES.md`](CAPTURE_MODES.md).

## High-Level Architecture

```
CameraView (SwiftUI)
 ├── CameraPreview          UIViewRepresentable → AVCaptureVideoPreviewLayer
 ├── Overlays               night wash, letterbox tint, capture flash, focus box,
 │                          ZoomDialOverlay, PanoOverlay, RecordingIndicator
 └── Controls               TopControlPill, ExposureSliderView, ZoomControl,
                            ModeSelector, GalleryThumbnail, ShutterButton, FlipButton
                                   │  @Published state / method calls
                                   ▼
CameraManager (ObservableObject)   ← effectively the view model AND capture engine
 ├── AVCaptureSession + inputs/outputs
 ├── Zoom mapping, mode switching, device selection
 ├── Photo pipeline (stills, Live Photo, Portrait)
 ├── Video pipeline (record → retime → save)
 └── Panorama pipeline (motion + frames → register → blend)
```

`CameraManager` is intentionally the single source of truth: all UI state the views
read (`cameraMode`, `currentZoom`, `panoProgress`, …) is `@Published` there, and all
user actions funnel into its methods. `CameraViewModel` exists but is a thin legacy
wrapper. Views live in `Views/`, with one file per control in `Views/Components/`.
Design constants (colors, radii, font specs, animation durations) live in
`Helpers/DesignTokens.swift` and mirror the design handoff spec.

## Capture Session Lifecycle

- `checkPermissionsAndSetup()` runs on appear: requests camera (and mic) access,
  then `setupSession()` configures the session inside a single
  `beginConfiguration`/`commitConfiguration` transaction.
- **Device selection** is centralized in `desiredVideoDevice(for:position:)`:
  - Back camera, most modes → the best **virtual multi-lens device**
    (triple → dual-wide → dual → wide). Virtual devices give the full zoom range
    and switch sub-cameras automatically as `videoZoomFactor` ramps.
  - Back camera, **Slo-Mo** → the *physical* wide-angle camera. High-frame-rate
    formats only exist on physical devices, never on virtual ones.
  - Front camera → wide angle, except **Portrait**, which uses the TrueDepth
    camera so depth delivery works.
- `setMode(_:)` reconfigures on a background queue: swaps the input if the mode
  needs a different device, adjusts outputs, sets the preset, and re-applies
  depth delivery. `switchCamera()` mirrors the same logic for front/back flips.
- **Output configuration** (`configureOutputs(for:)`): the
  `AVCaptureMovieFileOutput` is attached **only in video-family modes**. This is
  load-bearing: a connected movie output disables Live Photo capture at the
  AVFoundation level. Returning to a photo mode removes it and re-enables
  Live Photo delivery.

## Zoom

Zoom is expressed in **display units** (0.5×–8×) everywhere in the UI, and
converted at the device boundary:

- On virtual devices with an ultra-wide, hardware factor `1.0` is the ultra-wide
  (displayed `0.5×`), and the wide lens sits at the first entry of
  `virtualDeviceSwitchOverVideoZoomFactors` (typically `2.0`). That factor is
  cached as `wideLensZoomFactor`; `deviceZoom = displayZoom × wideLensZoomFactor`.
- `setZoom(_:ramped:)` clamps to `[minZoom, maxZoom]`, writes
  `videoZoomFactor`, and publishes `currentZoom`. `ramped: true` (used by preset
  taps) ramps at a rate chosen to last ~0.28s, matching the design's transition.
- `updateZoomLimits(for:)` recomputes the mapping and the preset list whenever
  the device changes (`[0.5, 1, 2]` with an ultra-wide, `[1, 2]` without,
  `[1]` on the front camera), and parks the device on the wide lens (1×).

**ZoomControl** (`Views/Components/ZoomControl.swift`) implements the two coupled
states from the design: the preset pill, and the arc dial that opens after ~6px of
drag. The mapping is logarithmic — the drag angle around a pivot below the screen
(`cx = width/2`, `cy = height×0.95`) maps to `log2(zoom)` at **16° per doubling**,
clamped to 0.5×–8×. A plain tap (< 6px) hit-tests the preset circles manually,
because the whole pill is one `DragGesture` surface. **ZoomDialOverlay** renders
the tick arc in a single `Canvas` (ticks at 1/15-doubling spacing, majors at
`.5 1 2 3 4 5 8`, ±33° visible, nearest tick highlighted yellow) — a Canvas
because ~60 positioned views re-diffing at drag rate would waste frame budget.

## Aspect Ratio & the Letterbox Tint

The preview layer aspect-fills the full screen, so the visible capture window for
an aspect ratio is **full width × (width × aspect)**, centered (4:3 → `W×4/3`,
16:9 → `W×16/9`, Square → `W`). Two pieces keep the promise "what the window
shows is what you get":

- `CameraView.letterboxTint` dims everything outside that window with
  `black.opacity(0.5)` (a tint, not a blackout, so you can still see what's
  excluded). It computes in a full-screen `GeometryReader` — the outer one is
  safe-area-bounded and would skew the math.
- `CameraManager.cropImage(_:to:)` maps the on-screen window back into image
  coordinates: compute the aspect-fill scale, take the fraction of the image
  inside the window, and center-crop (swapping axes for 90°-rotated EXIF
  orientations). The saved photo therefore matches the window exactly.

On a 19.5:9 screen a true 16:9 window still leaves small bars — that is
geometrically correct even though the original design called 16:9 "full bleed".

## Photo & Live Photo

`capturePhoto()` builds fresh `AVCapturePhotoSettings` per shot (flash on the back
camera only). When Live Photo is enabled — and the mode isn't Portrait — it
assigns a `livePhotoMovieFileURL`, and the delegate then:

1. Saves the **original** `fileDataRepresentation()` untouched. Re-encoding
   (e.g. cropping via `jpegData`) strips the Apple maker-note asset identifier
   that pairs the still with its `.mov`; without it, Photos silently downgrades
   the asset to a normal photo. Consequently **Live Photos save at full sensor
   frame** and skip the aspect crop.
2. Waits for `didFinishProcessingLivePhotoToMovieFileAt`, then saves both
   resources in one `PHAssetCreationRequest` (`.photo` + `.pairedVideo`).

Normal stills go through the aspect crop, are re-encoded at JPEG 0.95, and the
gallery thumbnail updates immediately, then refreshes from the photo library.

## Portrait

Portrait is a real depth pipeline, not a filter:

- `configureDepthDelivery(for:)` enables depth-data and portrait-matte delivery
  on the photo output when entering Portrait (support requires the depth-capable
  device *and* the `.photo` preset, so it runs after both are configured).
- The capture requests `isDepthDataDeliveryEnabled` +
  `isPortraitEffectsMatteDeliveryEnabled`.
- `applyPortraitEffect(to:from:)` composites with Core Image: if a person was
  detected, the **portrait effects matte** masks a `CIGaussianBlur`-ed copy of
  the frame behind the sharp subject (`CIBlendWithMask`); with no person, the
  **disparity map** is normalized to 0–1 and used as the mask, giving a
  distance-graduated blur. Blur radius is `imageWidth / 90`.
- On hardware without depth, Portrait degrades to a normal photo.

The blur is applied to the saved photo only; there is no live preview blur.

## Video, Slo-Mo & Time-Lapse

All three record through the movie output; the difference is configuration before
and retiming after. `AVCaptureMovieFileOutput` writes real-time timestamps, so
both slo-mo and time-lapse come out of it as normal-speed videos until retimed —
`processRecordedVideo(at:)` routes every finished clip accordingly.

- **Video / Cinematic / Time-Lapse** record at `.hd1920x1080`.
- **Slo-Mo** (`configureSloMoCapture`): picks the best high-FPS format
  (`findBestSloMoFormat` — highest frame rate, ties broken by resolution), locks
  the frame duration to it, and sets `sessionPreset = .inputPriority`. The
  `.inputPriority` part is critical: an explicit resolution preset overrides a
  hand-picked `activeFormat` at commit time and silently drops you to 30fps.
- **Retiming** (`exportRetimed`): builds an `AVMutableComposition`, scales its
  timeline with `scaleTimeRange`, and exports.
  - Slo-mo *stretches* by `captureFPS / 30` (240fps → 8× slower), audio included.
  - Time-lapse *compresses* by an adaptive factor
    (`timeLapseSpeedFactor`): `recordingDuration / 20s`, clamped to 5×–60×, so
    output lands near 20 seconds regardless of length. Audio is dropped, and an
    `AVMutableVideoComposition` pins output to 30fps so extreme speed-ups
    decimate frames instead of producing an impossible-fps stream.
  - If retiming fails, the original recording is saved rather than lost.

The saved slo-mo/time-lapse are uniformly retimed videos — they don't carry
Photos' editable speed-ramp metadata (that format is Apple-private).

## Panorama

Pano is a three-stage pipeline (all in `CameraManager`, UI in
`Views/Components/PanoOverlay.swift`):

1. **Sweep tracking** — `startPanorama()` locks AE/AWB (so seams match), attaches
   a transient `AVCaptureVideoDataOutput` (portrait-rotated buffers), and starts
   CoreMotion device-motion updates. The frame callback accumulates yaw
   (right-pan = clockwise from above = decreasing yaw; wrong-direction motion
   never rewinds) and publishes `panoProgress` against a 120° target sweep.
   Progress ≥ 1 auto-finishes; the shutter finishes early; sweeps under 8% are
   discarded.
2. **Keyframes** — every 12° of yaw the current frame is kept as a full-res
   `CGImage` (~11 keyframes per full sweep, each overlapping its neighbor by
   roughly two-thirds of the frame).
3. **Stitch** (`stitchPanorama`) — each consecutive pair is aligned with Vision's
   `VNTranslationalImageRegistrationRequest`; the motion-predicted offset
   (`pixelsPerDegree` from the lens FOV) acts as a plausibility check and
   fallback for low-texture scenes. Frames are placed at accumulated offsets on
   a canvas sized for vertical drift, each frame's leading edge fading in over
   half the overlap (`featheredImage`, a Core Image alpha-gradient mask) so
   overlaps cross-blend. The result is cropped to the vertical band covered by
   every frame and saved via the normal photo path.

Known limitation: alignment is translational, not homographic — close subjects
with strong parallax or heavy device roll can ghost in overlap zones. The next
escalation would be homography registration + cylindrical projection.

## Threading Model

- UI state is published on the main queue; session (re)configuration happens on
  a background queue in `setMode` and synchronously during setup.
- Photo delegate callbacks arrive on AVFoundation's internal queue; portrait
  compositing runs there, off the main thread.
- Pano frames arrive on the dedicated `panoQueue`; keyframe arrays are touched
  only there, and `finishPanorama` hops onto that queue to read them, which
  serializes against in-flight callbacks.
- Retiming exports run in a `Task` using async AVFoundation APIs.

## Permissions

Configured as build settings (`INFOPLIST_KEY_…` in the project): camera,
microphone, photo-library add/read. CoreMotion device-motion requires no
usage-description key.

## Known Trade-offs (by design)

| Area | Trade-off |
|------|-----------|
| Live Photo | Saved at full sensor frame; aspect crop skipped to preserve the pairing identifier |
| Slo-mo / Time-lapse | Uniformly retimed clips, no Photos speed-ramp badge (Apple-private metadata) |
| Slo-mo zoom | Pill shows `1×/2×` only — the physical wide camera has no ultra-wide reach |
| 16:9 | Shows small letterbox bars on 19.5:9 screens because the window is geometrically true |
| Portrait | No live preview blur; processed on save |
| Pano | Translational stitch; parallax-heavy scenes can ghost at seams |
| Time-lapse temp file | Long recordings buffer full 1080p video to disk before retiming (~1GB / 10min) |
