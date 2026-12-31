# Snipr architecture

Snipr is a screenshot and annotation app for macOS. It captures a window or region from a frozen
screen, stitches scrolling content into a single image, and extracts text from screenshots. It keeps
the original image separate from annotations so users can reopen and edit a capture.

## Code organization

[Package.swift](../Package.swift) defines three production targets and two test targets.
The production dependency chain is `Snipr` → `SniprKit` → `SniprCore`.

- [Snipr](../Sources/Snipr/main.swift) starts AppKit and installs the application delegate.
- [SniprKit](../Sources/SniprKit) connects the UI to macOS services. `App/` coordinates workflows,
  `Capture/` owns sessions and result windows, and `Canvas/` implements annotation and rendering.
  `Settings/` presents preferences. `Shared/` contains common controls and system services.
- [SniprCore](../Sources/SniprCore) contains UI-independent models and algorithms for selection,
  geometry, annotations, shape recognition and image stitching.

`Snipr` and `SniprKit` default to `@MainActor`. Frame processing, long-image composition and history
writes run off the main actor.

## Capture lifecycle

[SniprApp](../Sources/SniprKit/App/SniprApp.swift) connects menu commands and global shortcuts to
[CaptureCoordinator](../Sources/SniprKit/App/CaptureCoordinator.swift). The coordinator allows one
interactive capture at a time. Editors, pins and text results have independent lifetimes.

```text
CaptureCoordinator
├─ AreaCaptureSession → frozen selection
│  ├─ Image → CanvasView → FinishedCapture
│  ├─ Text  → crop snapshot → TextCapture
│  └─ Switch to scrolling → reuse selected region ─┐
└─ Direct scrolling → live selection ──────────────┴─→ ScrollingCaptureSession
```

[AreaCaptureSession](../Sources/SniprKit/Capture/AreaCapture/AreaCaptureSession.swift) captures each
display after an optional delay. Image mode attaches the annotation canvas to the selected display.
Text mode bypasses the canvas and sends the crop to `TextCapture`, which shows the recognition result
or copies it to the clipboard.

## Selection and scrolling

Frozen and live selection share [ScreenOverlay](../Sources/SniprKit/Capture/Overlay/ScreenOverlay.swift).
It coordinates one panel per display and a single active region. `OverlayView` handles the initial
selection with [RegionSelector](../Sources/SniprCore/RegionSelector.swift). Frozen selection uses a
snapshot and fixed window bounds. Live selection leaves the desktop visible and refreshes window bounds.
For image capture, the overlay hands its selector to `CanvasView` and reads the current region from it.
OCR and direct scrolling capture consume the initial selection without opening the canvas.

**Window snapshots.** In image mode, [WindowSnapshot](../Sources/SniprKit/Capture/AreaCapture/WindowSnapshots.swift)
subtracts the bounds of windows in front of each ordinary window to find partially covered windows.
It requests up to 6 independent snapshots alongside the display capture, prioritizing windows under
the pointer. The frames can differ slightly in time. Once the display capture finishes, the session
waits up to 50 ms for outstanding snapshots and keeps only those received for this selection session.

The frozen desktop is the default. When a click selects a window with a cached snapshot, the button
beside Edit toggles the window image in place. Preview and export share the active source, and
annotations stay intact. The first actual move, resize or keyboard nudge clears the window selection
and restores the desktop. Returning to the same bounds by dragging does not reselect the window.

Both scrolling paths pass a [ScreenRegion](../Sources/SniprKit/Capture/Overlay/ScreenRegion.swift) to
[ScrollingCaptureSession](../Sources/SniprKit/Capture/ScrollingCapture/ScrollingCaptureSession.swift).
`ScreenRegion` identifies the display and capture rectangle across AppKit and ScreenCaptureKit coordinate systems.
Switching from an unannotated area capture reuses the rectangle and starts a live stream.

A click-through indicator lets the user scroll the underlying app. `RegionFrameStream` excludes
Snipr's windows and requests higher frame rates for shorter regions to preserve overlap.
A background task feeds frames to [ScrollStitcher](../Sources/SniprCore/ScrollStitcher.swift) in order.
The panel limits its refresh rate and keeps only the latest preview so stitching never waits for the UI.

Finishing closes the panel and releases the coordinator for another capture. The stitching task
drains queued frames up to the height limit before the app composes the final image. Cancelling
discards pending work and skips composition.

## Shared canvas and cropping

`AreaCaptureSession` and `ImageEditor` host the same [CanvasView](../Sources/SniprKit/Canvas/CanvasView.swift).
Each implements `CanvasHost` to handle completion and cancellation. `RegionSelector` owns the crop.
`AnnotationEditor` applies gestures to `AnnotationDocument`, which owns annotation undo and redo.

**Non-destructive cropping.** The canvas spans the full snapshot or image. Annotations use source
points measured from its bottom-left corner. The editor starts with the whole image selected.
In the editor, cropping preserves the source, annotations and undo history, so expanding the crop
reveals previously hidden content. At output, `FinishedCapture` stores the cropped source and
translates annotations into its local coordinates.

**Scale and zoom.** Source scale maps source points to image pixels. Editor zoom maps the same
points to display points without changing output resolution.
[ZoomingScrollView](../Sources/SniprKit/Shared/UI/ZoomingScrollView.swift) adjusts the document
bounds to keep a fixed gutter around the image while preserving its origin. The zoom limit
accommodates Fit Width on narrow images and preserves the current zoom when the window shrinks.

**Interaction.** `CanvasView.canvasHit` uses the same rules for cursor feedback and mouse presses.
Annotation editing locks the crop. When unlocked, crop handles take priority over editable marks,
which take priority over moving the crop. [HandleLayout](../Sources/SniprCore/ResizeHandle.swift)
shares geometry between drawing and hit testing for both crop and annotation handles. It keeps
handles a fixed size on screen and separates crowded corners without changing the underlying shape.

## Annotation rendering

[AnnotationRenderer](../Sources/SniprKit/Canvas/AnnotationRenderer.swift) draws previews and exports.
`AnnotationLayers` orders mosaics below spotlights and ordinary marks. It assigns numbers before
raising the selected mark for preview, keeping numbering stable. Hit testing skips mosaics and
gives ordinary marks priority over spotlight openings.

**Overflow preview.** `Dimming` darkens the source outside the crop.
[RegionChrome](../Sources/SniprKit/Capture/Overlay/RegionChrome.swift) builds a separate grayscale
mask that fades the active annotation outside the crop, or all annotations during crop adjustment.
Outside the crop, mosaics show a white footprint and spotlights show an outline. Export clips all
drawing to the crop.

To keep redraws inexpensive on long images, the editor draws only the requested source pixels.
The canvas caches the mask for the visible area and invalidates it when the crop or viewport changes.

**Spotlights.** The renderer clips each rectangular or elliptical opening out of a shared overlay
separately so overlapping openings stay clear. It shades the crop once if any opening intersects it.

**Mosaics.** [SourceImage](../Sources/SniprKit/Canvas/SourceImage.swift) caches a
[PixelGrid](../Sources/SniprCore/PixelGrid.swift) per block size. Each cell stores one average color.
Moving or resizing the region reuses complete cells and resamples cut cells using only pixels inside
the region. The renderer enlarges the grid without interpolation and clips it to the brush stroke or
rectangle. Gaussian blur uses the cropped source directly.

## Output and editing

[FinishedCapture](../Sources/SniprKit/Canvas/ImageComposer.swift) pairs a rendered image for copying,
saving and display with the editable source and annotations. The editable source retains the
original pixels beneath mosaics and blurs. Pins and history preserve `gridOrigin`, the crop's
top-left offset in pixels within the original snapshot, so reopening restores the same mosaic
alignment. When re-pinning a crop, `ImageEditor` maps it back into the original pin's frame.

[CaptureHistory](../Sources/SniprKit/Capture/History/CaptureHistory.swift) stores editable captures
locally. Each revision has its own directory. An atomic index update commits the change. An edit can
replace only the revision it opened, so an older editor cannot overwrite a newer revision. Pins hold
independent snapshots and remain editable after history is cleared.
