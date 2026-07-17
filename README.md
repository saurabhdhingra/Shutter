# Shutter

A full-screen iOS camera app built with SwiftUI and AVFoundation, recreating the look and behavior of the native iPhone Camera: a live viewfinder overlaid with glassy translucent controls, eight capture modes, and real capture pipelines behind each of them.

## Features

- **Photo** — high-resolution stills with flash, aspect-ratio cropping that matches the on-screen frame exactly, tap-to-focus, and exposure bias.
- **Live Photo** — paired still + motion clip saved as a genuine Live Photo (plays on long-press in Photos).
- **Portrait** — depth-based background blur using the person-segmentation matte (or a distance-graduated disparity fallback for non-person subjects). Uses the TrueDepth camera on the front, multi-lens depth on the back.
- **Video / Square** — 1080p movie recording with elapsed-time indicator; Square mode couples the aspect ratio.
- **Slo-Mo** — captures at the device's highest frame rate (120/240fps) on the physical wide camera, then retimes to true slow motion at 30fps playback.
- **Time-Lapse** — records normally, then compresses the timeline with an adaptive speed factor (5×–60×, targeting a ~20s output regardless of recording length).
- **Pano** — motion-driven sweep with the arrow-on-baseline guide UI; frames are aligned with Vision feature registration and composited with feathered seams.
- **Zoom** — preset pill (`.5× / 1× / 2×`) plus a draggable arc dial (16° of arc per zoom doubling, 0.5×–8×), driving continuous lens changes across the virtual multi-lens camera. Pinch-to-zoom works too.
- **Controls** — flash cycle, night mode wash, exposure slider (±2 EV), aspect ratio (4:3 / 16:9 / Square) with live letterbox tint, front/back flip, and a gallery thumbnail of the last capture.

## Requirements

- Xcode 26, iOS 26 deployment target
- A physical iPhone — the camera, depth, high-frame-rate, and motion APIs do nothing useful in the Simulator
- Multi-lens features degrade gracefully: `.5×` appears only with an ultra-wide, Portrait blur needs a depth-capable camera, Slo-Mo needs a ≥120fps format

## Getting Started

1. Open `Shutter.xcodeproj` in Xcode.
2. Select your team under Signing & Capabilities.
3. Build and run on a device. Grant camera, microphone, and photo-library access on first launch (usage descriptions are configured in the target's build settings).

## Project Structure

```
Shutter/
├── Shutter/                    # App entry point, Info.plist, assets
├── Models/
│   └── CameraManager.swift     # The capture engine (see docs/ARCHITECTURE.md)
├── ViewModels/
│   └── CameraViewModel.swift   # Thin wrapper (most state lives in CameraManager)
├── Views/
│   ├── CameraView.swift        # Root screen: preview + overlays + controls
│   ├── CameraPrview.swift      # AVCaptureVideoPreviewLayer wrapper (tap/pinch)
│   └── Components/             # Shutter, zoom pill/dial, mode row, pano strip, …
├── Helpers/
│   ├── DesignTokens.swift      # Colors, geometry, typography from the design spec
│   └── Extensions.swift        # AVCaptureDevice helpers (slo-mo format, focus)
├── docs/
│   ├── ARCHITECTURE.md         # Deep technical documentation
│   └── CAPTURE_MODES.md        # Implementation deep dive: Portrait, Pano, Slo-Mo, Time-Lapse
└── design_handoff_camera_app/  # HTML design prototype + spec (reference only)
```

## Documentation

- [`docs/ARCHITECTURE.md`](docs/ARCHITECTURE.md) — the capture session lifecycle, device selection, the display-zoom mapping, how each mode's pipeline fits together, threading, and known trade-offs.
- [`docs/CAPTURE_MODES.md`](docs/CAPTURE_MODES.md) — an implementation deep dive into the four non-trivial modes: Slo-Mo (HFR formats and retiming), Time-Lapse (adaptive compression and frame decimation), Portrait (depth delivery and matte compositing), and Panorama (motion tracking, Vision registration, feathered stitching).

## Design

The UI is a high-fidelity recreation of the HTML prototype in `design_handoff_camera_app/` — see its `README.md` for the original spec (colors, geometry, typography, and interactions). All values are centralized in `Helpers/DesignTokens.swift`.
