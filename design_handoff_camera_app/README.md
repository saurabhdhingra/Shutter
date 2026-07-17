# Handoff: iPhone Camera App

## Overview
A full-screen, portrait iOS camera experience: a live viewfinder overlaid with glassy, translucent controls. It covers photo/video capture, a horizontally-scrolling mode selector, top capture toggles (flash, Live Photo, Night mode, exposure, aspect ratio), zoom presets, front/back flip, and a gallery thumbnail of the last capture.

## About the Design Files
The files in this bundle are **design references created in HTML** — a working prototype showing the intended look, layout, and behavior. They are **not production code to copy**. The task is to **recreate this design natively in iOS (SwiftUI + AVFoundation)** using the target app's existing patterns and camera stack. Where the app already implements a feature (capture pipeline, permissions, storage), **extend and re-skin it to match this design** rather than rebuilding from scratch. Use the HTML only to read exact measurements, colors, typography, and interaction behavior.

## Fidelity
**High-fidelity.** Colors, typography, spacing, control geometry, and interactions are final. Recreate the UI to match, adapting to native SwiftUI components and the app's existing conventions. The one intentional deviation: the HTML uses the webcam via `getUserMedia`; on iOS this maps to `AVCaptureSession`.

## Screens / Views

### Camera (single screen)
- **Purpose**: Frame a shot, choose a mode, adjust capture settings, and capture a photo or video.
- **Layout** (top → bottom, all overlaid on a full-bleed viewfinder):
  1. **Viewfinder** — fills the entire safe area, `object-fit: cover` equivalent (AVCaptureVideoPreviewLayer with `videoGravity = .resizeAspectFill`). Front camera is horizontally mirrored.
  2. **Status bar** — time (left), signal/battery glyphs (right). On device, use the real system status bar; this is only mocked in HTML.
  3. **Top control pill** — centered glass capsule with 5 controls.
  4. **Exposure slider** — appears below the pill only when exposure is toggled on.
  5. **Zoom pill** — centered glass capsule, `.5×` / `1×` / `2×` (rear) or single `1×` (front), sits above the mode row.
  6. **Mode selector** — horizontally scrollable row of uppercase labels, active one highlighted.
  7. **Bottom bar** — gallery thumbnail (left), shutter (center), flip (right).

## Components

### Viewfinder
- Full screen. Background fallback gradient `radial-gradient(120% 90% at 50% 30%, #1b1b1f 0%, #050506 100%)`.
- **Night mode wash**: overlay `rgba(255,180,90,0.10)`, fades in/out over `0.3s ease`.
- **Aspect letterbox bars**: black bars top & bottom, height animates `0.25s ease`:
  - `4:3` → `9%` each
  - `16:9` → `0%` (full bleed)
  - `Square` → `20%` each
- **Zoom transform**: viewfinder scales by zoom factor, `transform 0.28s ease`.
- **Capture flash**: full-screen white overlay, keyframe `camFlash` — opacity 0 → 0.9 (12%) → 0 over `0.5s ease-out`. Only fires when flash ≠ off.

### Top control pill
- Container: `padding: 7px 10px`, `border-radius: 22px`, `background: rgba(20,20,22,0.42)`, `backdrop-filter: blur(18px)`, `border: 0.5px solid rgba(255,255,255,0.12)`.
- 5 buttons, each ~`36px` tall, icon in currentColor. Inactive icon `rgba(255,255,255,0.92)`; active/enabled `#ffd60a` (system yellow).
  - **Flash** — lightning bolt. Cycles `off → auto → on`. Yellow when not off.
  - **Live Photo** — concentric dashed ring with solid center dot. Toggles; yellow when on (default on).
  - **Night mode** — crescent moon. Toggles; yellow when on. Enables warm wash.
  - **Exposure** — star/aperture glyph. Toggles the exposure slider; yellow when slider open or exposure ≠ 0.
  - **Aspect** — text label (`4:3` / `16:9`), font `12px / 700`. Cycles between the two (locked to `Square` when mode = Square). Yellow at `16:9` or in Square mode.

### Exposure slider (conditional)
- Glass capsule matching the top pill. Range `-2…2`, step `0.1`, `accent-color: #ffd60a`. Shows `−` / `+` glyphs and a signed value label (e.g. `+0.5`), color `#ffd60a`. Adjusting brightens/darkens capture (`brightness(1 + exposure*0.25)` applied at capture time in HTML; map to AVCaptureDevice `setExposureTargetBias` on device).

### Zoom control (preset pill + draggable dial)
- **Preset pill** (default state): glass capsule, `padding: 4px`, `border-radius: 26px`. Each preset is a `40px` circle, font `13px / 700`. The preset nearest the current zoom is active: `background: rgba(0,0,0,0.55)`, color `#ffd60a`, label shows the `×` suffix (e.g. `1×`); others transparent bg, white label without suffix. Presets: `.5`, `1`, `2`. Tapping a preset jumps zoom to that value.
- **Draggable dial** (like the real iOS Camera): press on the pill and drag to continuously set zoom. The pill collapses and an arc of tick marks fades in across the lower third, with labeled major stops (`.5× 1× 2× 3× 4× 5× 8×`) and finer minor ticks between. A fixed yellow triangle indicator marks the top of the arc; a large yellow readout (`24px / 700`) shows the live value (e.g. `2.4×`). Releasing collapses the dial back to the pill.
- **Mapping**: zoom is logarithmic. Angle around a pivot below the screen maps to `log2(zoom)` at **16° per doubling**; range clamped to `0.5×–8×`. Dragging toward the larger end (clockwise/right) increases zoom. On device, map the continuous value to `AVCaptureDevice.videoZoomFactor` (and switch virtual sub-cameras at the appropriate ramp points on multi-lens phones). Drag interaction is attached with pointer events; open the dial only after ~6px of movement so a plain tap still selects a preset.
- Tick geometry (for visual parity): pivot `cx = width/2`, `cy = height*0.95`; tick radius `R = height*0.29`; labels at `R + 24`; render ticks within ±33° of the top. Minor tick `1.5×11px`, major `2.5×20px`; the tick nearest the indicator and its label turn `#ffd60a`.

### Mode selector
- Row, `gap: 26px`, horizontal scroll (hidden scrollbar), scroll-snap center, `padding: 0 40px`.
- Labels uppercase, `font-size: 12px`, `font-weight: 700`, `letter-spacing: 0.6px`.
- Order: `Time-lapse, Slo-mo, Cinematic, Video, Photo, Portrait, Square, Pano`. Default active: **Photo**.
- Active color `#ffd60a`; inactive `rgba(255,255,255,0.55)`.
- Video-family modes (`Video, Cinematic, Slo-mo, Time-lapse`) switch the shutter to record behavior. `Square` forces aspect to Square; leaving Square restores `4:3`.
- Mode switching is disabled while recording.

### Shutter (center of bottom bar)
- `74px` tap target. Fixed outer ring: `4px solid #fff` circle.
- Inner fill animates `all 0.18s ease`:
  - Photo modes idle: `62px` white circle, `border-radius: 50%`.
  - Video modes idle: `62px` **red** (`#ff453a`) circle.
  - Recording: shrinks to `26px` red rounded square (`border-radius: 7px`).

### Gallery thumbnail (left)
- `52px` square, `border-radius: 10px`, `border: 1.5px solid rgba(255,255,255,0.35)`, `background: rgba(255,255,255,0.06)`. Shows last captured image (`object-fit: cover`); empty until first capture. On device, load the most recent asset from PHPhotoLibrary; tap opens the gallery.

### Flip (right)
- `52px` circle, `background: rgba(60,60,64,0.55)` + `blur(18px)`, rotating-arrows icon in white. Toggles `user`/`environment` (front/back) and restarts the session. Front camera resets zoom presets to a single `1×`.

### Recording indicator (conditional)
- Appears top-center while recording: glass chip with a pulsing red dot (`#ff453a`, keyframe `recPulse`, 1s) and a tabular `MM:SS` timer.

### Panorama capture (Pano mode)
Active only when `mode === 'Pano'`. A horizontal sweep strip is centered vertically on the viewfinder.
- **Capture strip**: `74%` width, `116px` tall, `border-radius: 5px`, `1px solid rgba(255,255,255,0.4)` border, `overflow: hidden`. A large soft scrim around it (`box-shadow: 0 0 0 100vmax rgba(0,0,0,0.28)`) dims the rest of the frame.
- **Idle** (in Pano, not yet started): strip shows the level baseline + arrow parked at the left edge; prompt reads "Tap shutter, then pan right". Zoom pill and mode selector remain visible.
- **Sweeping** (after shutter tap): a progress value `0 → 1` drives the sweep left→right.
  - **Uncaptured scrim**: black `rgba(0,0,0,0.5)` panel pinned to the right, `width = (1 − progress)`; the captured (left) region shows the live viewfinder through.
  - **Level baseline**: `2px` horizontal line at vertical center, `rgba(255,255,255,0.45)`, full strip width (the alignment guide the user keeps the arrow on).
  - **Leading edge**: `2px` vertical `#ffd60a` line with glow at `left = progress`.
  - **Guide arrow**: `#ffd60a` right-pointing triangle (~30px) centered vertically, tracking `left = progress`.
  - Prompt reads "Move continuously". Zoom pill and mode selector are **hidden** during the sweep; mode switching is disabled.
- **Shutter during Pano**: idle → start sweep; sweeping → stop early and finalize. Auto-finishes when progress reaches 1 (~6s full sweep in the prototype). A pano is saved only if progress > ~0.08 (a too-short sweep is discarded). The shutter shows the same `26px` red rounded-square as recording while sweeping.
- On device this maps to `AVCaptureSession` panorama stitching (or a custom frame-stitch pipeline). The sweep progress is driven by real device motion / horizontal displacement rather than a timer; keep the arrow locked to the baseline as the alignment cue.

## Interactions & Behavior
- **Shutter tap**:
  - Photo modes → capture still, run flash animation (if flash ≠ off), update gallery thumbnail.
  - Video modes → toggle recording; start/stop a 1s-interval timer; capture a still frame as the thumbnail on stop.
- **Flip** → switch camera, restart session, reset zoom presets.
- **Mode tap** → set active mode (disabled during recording and pano sweep); Square couples aspect.
- **Pano** → shutter starts a left-to-right sweep with a moving arrow on a level line; shutter again (or reaching the end) finalizes and stitches the panorama.
- **Top toggles** → each cycles/toggles its own state and recolors to yellow when active.
- **Exposure** → toggles inline slider; value updates live.
- **Transitions**: night wash `0.3s`, letterbox `0.25s`, zoom `0.28s`, shutter morph `0.18s`, flash `0.5s`, rec-dot pulse `1s`.

## State Management
- `mode` (string, default `Photo`)
- `flash` (`off | auto | on`, default `off`)
- `livePhoto` (bool, default `true`)
- `night` (bool, default `false`)
- `aspect` (`4:3 | 16:9 | Square`, default `4:3`)
- `exposure` (float `-2…2`, default `0`) + `showExposure` (bool)
- `zoom` (continuous number, default `1`, range `0.5–8`) + `dialOpen` (bool, true while dragging the dial)
- `facing` (`user | environment`, default `user`)
- `lastShot` (image data / asset ref, nullable)
- `recording` (bool) + `elapsed` (seconds)
- `panoActive` (bool) + `panoProgress` (float `0–1`, sweep completion) — Pano mode only
- Session lifecycle: start on appear, stop on disappear, restart on flip. Handle camera-permission denial with a fallback message ("Allow camera access to see the live viewfinder.").

## Design Tokens
**Colors**
- Accent / active: `#ffd60a` (system yellow)
- Record / destructive: `#ff453a`
- Text on viewfinder: `rgba(255,255,255,0.92)`; dimmed: `rgba(255,255,255,0.55)`
- Glass fill: `rgba(20,20,22,0.42)`; flip button fill: `rgba(60,60,64,0.55)`
- Glass border: `0.5px solid rgba(255,255,255,0.12)`
- Viewfinder fallback: `radial-gradient(120% 90% at 50% 30%, #1b1b1f, #050506)`
- Night wash: `rgba(255,180,90,0.10)`

**Geometry**
- Backdrop blur: `18px` (controls), `14px` (rec chip)
- Radii: pill `22px`, zoom pill `26px`, zoom button `50%`, thumbnail `10px`, shutter ring `50%`, rec square `7px`
- Shutter: outer `74px` / ring `4px`; inner `62px` idle → `26px` recording
- Thumbnail & flip: `52px`

**Typography** (system font: SF Pro / `-apple-system`)
- Status time: `15px / 600`
- Mode labels: `12px / 700`, uppercase, `letter-spacing: 0.6px`
- Zoom labels: `13px / 700`
- Aspect / exposure labels: `12px / 700`

## Assets
No image assets — all icons are inline SVG (flash bolt, Live Photo ring, moon, exposure star, rotating-arrows flip). Recreate as SF Symbols where possible: `bolt.fill`, `livephoto`, `moon.fill`, exposure via a custom glyph or `plusminus.circle`, flip via `arrow.triangle.2.circlepath.camera.fill`.

## Files
- `Camera.dc.html` — the full prototype (markup + logic). Read this for exact values and behavior.
- `support.js` — runtime for the prototype (not needed for the native build).
- `CLAUDE_CODE_PROMPT.md` — paste-ready prompt for Claude Code.
