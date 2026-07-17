# Claude Code Prompt — iOS Camera App

Paste the block below into Claude Code from the root of the iOS project. It assumes a partial camera implementation already exists; adjust the "What already exists" section to match your repo before running.

---

You are working in an existing iOS app. I'm handing you an HTML design prototype (`Camera.dc.html`) and its written spec (`README.md`) in `design_handoff_camera_app/`. **Read both first.** Your job is to build the camera screen described there **natively in SwiftUI + AVFoundation**, matching the design pixel-for-pixel, while reusing whatever camera plumbing already exists in this repo.

## What already exists (edit this to match your codebase)
- A camera capture service is already wired up (e.g. `CameraService` / `CaptureSession` with `AVCaptureSession`, device discovery, and photo capture).
- Camera & photo-library **permissions** are already requested and handled.
- Captured photos are already **saved** to the photo library, and there's an existing way to read the most recent asset.
- Basic **front/back switching** and **still capture** work.

**Do not rebuild these.** Extend and re-skin them. If any of the above is missing or different in reality, tell me before proceeding.

## What to build
A single full-screen portrait `CameraView` with a live `AVCaptureVideoPreviewLayer` (`.resizeAspectFill`) and glassy translucent controls overlaid on top. Match the exact colors, geometry, typography, and transitions in `README.md`.

### Controls to add (in priority order)
1. **Mode selector** — horizontally scrolling row: Time-lapse, Slo-mo, Cinematic, Video, Photo, Portrait, Square, Pano. Default Photo. Active label in `#ffd60a`. Video-family modes switch the shutter to record mode. Disabled during recording. Wire Photo/Video/Square to real capture; the rest can be visually present but no-op with a `// TODO` until their pipelines exist.
2. **Shutter** — 74px ring; white circle for photo, red circle for video, morphs to a 26px red rounded square while recording (`0.18s` animation). Hook into the existing capture service.
3. **Flip** — reuse existing front/back switch; restart preview; reset zoom presets.
4. **Gallery thumbnail** — 52px rounded square showing the most recent library asset; tap opens the gallery.
5. **Top control pill** — flash (off/auto/on → map to `AVCapturePhotoSettings.flashMode`), Live Photo toggle (use `AVCapturePhotoOutput.isLivePhotoCaptureEnabled` if supported), Night mode (visual warm wash + longer exposure where available), exposure (inline slider → `setExposureTargetBias`), aspect ratio (4:3 / 16:9 / Square via letterbox bars + output cropping).
6. **Zoom** — preset pill (.5×/1×/2×) plus a **draggable arc dial**: press-drag to set zoom continuously (log scale, 0.5×–8×), with labeled tick stops and a live yellow readout. Map to `AVCaptureDevice.videoZoomFactor` (+ virtual-device switchover on multi-camera phones). See README "Zoom control" for exact geometry and mapping.
7. **Recording indicator** — pulsing red dot + `MM:SS` timer chip while recording.

## Constraints & conventions
- Use **SwiftUI**; wrap the preview layer in a `UIViewRepresentable` if needed.
- Match this repo's existing architecture (MVVM/observable objects, DI, naming). Put capture state in a `@Observable` / `ObservableObject` view model; keep the design tokens in one place.
- Recreate icons as **SF Symbols** (see README's Assets section); don't ship the SVGs.
- All measurements, colors, radii, blur values, and animation durations come from `README.md` — use them exactly. Glass = ultra-thin material tinted `rgba(20,20,22,0.42)` with a `0.5px` white-alpha hairline border.
- Respect safe areas; the system status bar replaces the mocked one in the HTML.
- Handle permission-denied with the fallback message from the spec.

## Deliverable
- The new/updated SwiftUI views + view model.
- A short note listing which features you wired to real capture vs. left as visual `// TODO` stubs, and any places your assumptions about the existing code were wrong.

Start by reading the two handoff files and summarizing the plan back to me before writing code.
