# Capture Modes — Implementation Deep Dive

A detailed walkthrough of how Portrait, Panorama, Time-Lapse, and Slo-Mo are
implemented in `Models/CameraManager.swift`. Read
[`ARCHITECTURE.md`](ARCHITECTURE.md) first for the session lifecycle and the
shared plumbing these modes sit on.

---

## Slo-Mo

**Idea:** capture at the sensor's highest frame rate, then stretch the timeline
so playback is genuinely slow — not just a high-FPS file that plays at real speed.

### 1. Getting onto hardware that can do it

High-frame-rate (120/240fps) formats exist **only on physical cameras**. The
app's default back camera is a *virtual* multi-lens device (chosen for zoom lens
switching), and virtual devices expose no HFR formats — `findBestSloMoFormat()`
would simply return nil and the mode would silently record normal video.

So `desiredVideoDevice(for:position:)` special-cases slo-mo:

```swift
if mode == .sloMo && position == .back {
    return AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back)
}
```

`setMode` calls `reconfigureVideoInputIfNeeded(for:)`, which swaps the session
input when the desired device differs from the current one, then reconfigures
focus/exposure and zoom limits for the new device. Leaving slo-mo swaps back to
the virtual device. `switchCamera()` goes through the same selection and
re-applies the slo-mo format after a flip, because a fresh input starts on a
default format. A visible side effect: the zoom pill shows `1×/2×` in slo-mo —
the physical wide camera has no ultra-wide reach, and the preset list is derived
from the device's real range.

### 2. Locking the format (`configureSloMoCapture`)

`findBestSloMoFormat()` (in `Helpers/Extensions.swift`) scans `device.formats`
for anything with `maxFrameRate >= 120` and picks the **highest frame rate,
ties broken by resolution** — the naive `formats.first` would select the
lowest-resolution match.

The critical line is:

```swift
session.sessionPreset = .inputPriority
```

An explicit resolution preset (`.hd1920x1080` etc.) *owns* the device format:
when the configuration transaction commits, the session resets `activeFormat`
to match the preset, silently discarding the hand-picked HFR format and
recording at ~30fps. `.inputPriority` tells the session to defer to whatever
`activeFormat` the code set. This single line is the difference between real
slo-mo and "normal video".

With the format applied, `activeVideoMinFrameDuration` and
`activeVideoMaxFrameDuration` are both pinned to the format's maximum rate, so
capture runs at exactly 240fps (or 120 on lesser hardware). If no HFR format
exists at all (very old devices, some front cameras), the code falls back to a
normal 1080p preset — recording still works, it just isn't slow.

### 3. Retiming (`retimeSloMo` → `exportRetimed`)

`AVCaptureMovieFileOutput` writes **real-time timestamps**: a 240fps recording
is a 240fps file that plays at 1× speed. Photos does not auto-slow such files
(Apple's own slo-mo assets carry private speed-ramp metadata).

After recording, `processRecordedVideo(at:)` routes the clip to `retimeSloMo`:

- Read the video track's `nominalFrameRate`; `slowFactor = fps / 30`.
  240fps → 8× slower, 120fps → 4×. If the factor is ≤ 1 (fallback recording),
  the original file is saved unchanged.
- `exportRetimed` builds an `AVMutableComposition` with the video and audio
  tracks, then calls `scaleTimeRange(fullRange, toDuration: duration × factor)`.
  Every sample keeps its content but its presentation time is stretched — the
  240 captured frames that spanned one real second now span 8 playback seconds,
  yielding a smooth 30fps slow-motion stream. Audio stretches with it (deep,
  slowed sound, matching the classic slo-mo feel).
- Export with `AVAssetExportPresetHighestQuality`; on any failure the original
  recording is saved so footage is never lost.

---

## Time-Lapse

**Idea:** the exact inverse of slo-mo — record normally, then *compress* the
timeline. The original implementation captured full-res stills on a 0.5s timer
and stitched them with `AVAssetWriter`; it was replaced because it exceeded
H.264's per-frame pixel limits (silent encode failures), drew un-rotated
buffers (squashed frames), ballooned memory (every frame retained as `UIImage`),
and encoded synchronously on the main thread. Recording video and retiming it
is reliable and memory-flat.

### 1. Recording

Time-lapse is treated as a video-family mode: `configureOutputs(for:)` attaches
the movie output and `setMode` selects `.hd1920x1080`. The recording indicator
shows *real* elapsed time — a 5-minute time-lapse means 5 minutes of recording.

### 2. Adaptive speed (`timeLapseSpeedFactor(forRecordingDuration:)`)

A fixed factor makes short tests useless (30s ÷ 30× = 1s clip) and long
recordings bloated. The factor is derived from the recording length, aiming the
**output** at ~20 seconds, clamped to 5×–60×:

```swift
factor = clamp(duration / 20s, 5, 60)
```

| Recording | Factor | Output |
|-----------|--------|--------|
| 30 s      | 5× (floor) | 6 s |
| 2 min     | 6×     | 20 s |
| 10 min    | 30×    | 20 s |
| 1 h       | 60× (cap) | 60 s |

The three constants (20s target, 5× floor, 60× cap) are the tuning knobs.

### 3. Compression with frame decimation

`exportRetimed` is shared with slo-mo, but time-lapse passes
`durationMultiplier: 1/factor` and `outputFrameRate: 30`, and drops audio
(time-lapses are silent).

The `outputFrameRate` parameter matters: compressing a 30fps recording 30×
crams 1800 frames into 2 seconds — a nominal **900fps** stream, beyond what
H.264 levels allow, so a plain export would fail or produce garbage. An
`AVMutableVideoComposition` with `frameDuration = 1/30` forces the exporter to
*sample* the composition at 30fps, which decimates frames properly (keep 1 of
every 30) instead of trying to encode them all. The video composition also has
to re-apply the track's `preferredTransform` through a layer instruction and
compute `renderSize` from the transformed natural size — once a video
composition is attached, the track-level transform is ignored, and skipping
this step yields sideways output.

### Trade-off

Long sessions buffer the full 1080p recording to a temp file before retiming
(~1GB per 10 minutes). Fine for minutes-scale lapses; hour-scale lapses would
want a frame-dropping capture pipeline instead.

---

## Portrait

**Idea:** a real depth pipeline — capture depth alongside the photo, keep the
subject sharp, blur the background — not a uniform filter.

### 1. Getting depth-capable hardware

Depth requires either a multi-lens back camera (disparity from two lenses — the
virtual device already in use qualifies) or the TrueDepth front camera.
`desiredVideoDevice` returns `.builtInTrueDepthCamera` for front-facing
Portrait; the plain front wide-angle has no depth.

### 2. Enabling delivery (`configureDepthDelivery(for:)`)

```swift
photoOutput.isDepthDataDeliveryEnabled = wantsDepth && photoOutput.isDepthDataDeliverySupported
photoOutput.isPortraitEffectsMatteDeliveryEnabled = wantsDepth && photoOutput.isPortraitEffectsMatteDeliverySupported
```

Two subtleties:

- **Ordering.** `isDepthDataDeliverySupported` is only true once the
  depth-capable input is connected *and* the preset is `.photo`. The call
  therefore runs at the end of every session-config transaction (`setupSession`,
  `setMode`, `switchCamera`), after inputs and preset are settled. Enabling it
  earlier throws.
- **Scoped to Portrait.** Depth delivery costs power and constrains formats, so
  it's switched off in every other mode.

Capture then opts in per shot (`settings.isDepthDataDeliveryEnabled`, etc.).
Live Photo is explicitly skipped in Portrait — the two don't combine (Apple's
camera makes the same call).

### 3. Compositing (`applyPortraitEffect(to:from:)`)

Runs in the photo delegate, off the main thread. Two mask sources, best first:

- **Person matte** (`photo.portraitEffectsMatte`): a high-quality
  person-segmentation mask produced by the system when a person is detected —
  white where the subject is, black background, soft hair-level edges.
- **Disparity fallback** (`photo.depthData`): for non-person subjects. The
  disparity map (closer = larger values) is converted to 32-bit float and
  normalized to 0–1 by scanning the buffer for min/max and applying a
  `CIColorMatrix` scale + bias (`normalizedDisparityImage`). Used as a blend
  mask this gives *distance-graduated* blur — nearer things stay sharper —
  rather than a binary cutout.

The composite itself:

```swift
blurred = base.clampedToExtent()
              .applyingFilter("CIGaussianBlur", radius: width / 90)
              .cropped(to: base.extent)
result  = base.applyingFilter("CIBlendWithMask",
              background: blurred, mask: scaledMask)
```

Details that matter:

- `clampedToExtent()` before the blur extends edge pixels infinitely so the
  gaussian doesn't pull in transparent black at the borders (dark halo), then
  the crop restores the original extent.
- Depth/matte buffers are much lower resolution than the photo (matte ~half,
  disparity ~640×480); the mask is scaled up to the photo's extent with an
  affine transform.
- Everything is done in the **raw sensor orientation**: the base `CIImage`
  comes from the un-rotated `cgImage`, and both matte and disparity buffers are
  delivered in that same space, so no orientation juggling is needed — the
  final `UIImage` re-attaches the original orientation.
- Blur radius scales with the image (`width / 90` ≈ 34px on a 12MP still), so
  the effect strength is resolution-independent.

If the capture carries no depth at all (unsupported hardware), the method
returns nil and the photo saves unprocessed — graceful degradation, no error.
The result flows through the normal aspect-crop and save path. There is no live
preview blur; that would require `AVCaptureDepthDataOutput` plus a real-time
rendering pipeline.

---

## Panorama

**Idea:** a sweep driven by real device motion, stitched by *measuring* how the
images actually moved rather than trusting the gyro. Three stages: track,
collect, stitch.

### 1. Tracking the sweep

`startPanorama()`:

- **Locks AE and white balance.** Exposure drifting mid-sweep would make every
  seam visible as a brightness step; locking makes overlapping regions blend
  invisibly. Restored to continuous-auto on finish.
- Attaches a transient `AVCaptureVideoDataOutput` (BGRA, late frames dropped,
  `videoRotationAngle = 90` so buffers arrive portrait-oriented), with
  callbacks on a dedicated serial queue (`panoQueue`).
- Starts CoreMotion device-motion updates at 60Hz.

Every frame callback reads the current attitude yaw. Panning right rotates the
device clockwise (seen from above), which *decreases* yaw, so travel
accumulates as `lastYaw − yaw`, wrapped into ±π by `shortestAngle` (yaw jumps
at the ±180° boundary). Accumulation is clamped at ≥ 0 — panning the wrong way
never rewinds captured progress. Published progress is
`traveled / 120°` (the target sweep); reaching 1.0 auto-finishes, the shutter
finishes early, and sweeps under **8%** are discarded as accidental taps.

### 2. Collecting keyframes

Every **12° of yaw**, the current frame is rendered to a full-resolution
`CGImage` and kept, along with the yaw at which it was taken. Geometry: the
portrait frame's horizontal field of view is
`videoFieldOfView × (width / height)` ≈ 38° on the wide lens (the published
FOV spans the sensor's long side, which is the frame *height* in portrait). So
consecutive keyframes overlap by ~26° — roughly **two-thirds of the frame** —
which gives the registration step plenty of shared content. A full sweep keeps
~11 keyframes (~90MB transient, released after stitching).

### 3. Stitching (`stitchPanorama`)

For each consecutive pair:

1. **Predict** the horizontal offset from motion:
   `predictedDX = Δyaw × pixelsPerDegree`, where
   `pixelsPerDegree = frameWidth / horizontalFOV`.
2. **Measure** the true offset with Vision:
   `VNTranslationalImageRegistrationRequest` feature-matches the two images and
   returns the pixel translation that aligns the newer frame onto the older —
   including the vertical drift of an unsteady hand, which gyro data can't see.
   (Vision's y-axis points up; `ty` is negated into UIKit space.)
3. **Gate** the measurement: it's accepted only if it lands within
   0.25×–1.75× of the prediction and vertical drift is under 12% of the frame
   height. Feature matching fails confidently on low-texture scenes (blank
   walls, sky); outside the gate, the motion-predicted offset is used instead.
   The pano always completes — quality degrades to gyro accuracy rather than
   breaking.

Offsets accumulate into per-frame canvas positions. Compositing:

- The canvas is `lastX + frameWidth` wide and tall enough to contain the
  vertical drift range.
- Frames draw left to right. Each frame after the first is pre-processed by
  `featheredImage`: a `CISmoothLinearGradient` alpha mask fades the frame's
  left edge in over **half the overlap width** (capped at 300px), so the new
  frame cross-dissolves into the previous one across the overlap instead of
  cutting hard. Combined with the AE lock, seams effectively disappear on
  static scenes.
- Finally the canvas is cropped to the **vertical band covered by every
  frame** — drift makes frames sit at slightly different heights, and the crop
  trims the ragged top/bottom edges. If drift ate more than half the frame
  height, the pano is rejected rather than saved as a sliver.

The result saves through the standard photo path (JPEG 0.95, library +
thumbnail).

### Limitations and the next escalation

Alignment is **translational**: each frame is shifted, not warped. That's an
approximation of the correct model (rotating camera ⇒ per-frame homography
projected onto a cylinder). Consequences: distant/room-scale scenes stitch
cleanly, but close subjects with strong parallax, or heavy device roll, can
ghost inside overlap zones. The upgrade path, if ever needed:
`VNHomographicImageRegistrationRequest` per pair, warp via
`CIPerspectiveTransform` onto a cylindrical projection, then the same feathered
compositing. Substantially more math (accumulated homography drift needs
correction), which is why translational + feathering was chosen as the
quality/complexity sweet spot.
