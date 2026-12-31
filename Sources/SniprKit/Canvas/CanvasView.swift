import AppKit
import SniprCore

/// Edits annotations and the output region in the original image's coordinates.
final class CanvasView: NSView {
    enum Surface {
        case image(SourceImage)
        case overlay(RegionSelector, snapshot: SourceImage?)
    }

    private let isOverlay: Bool
    private var selector: RegionSelector {
        didSet {
            if oldValue.region != selector.region { overflowMask = nil }
        }
    }
    /// When replacing a selection, there is no region until the pointer leaves its pixel or the click ends.
    var region: CGRect? { selector.region }
    var isAdjustingRegion: Bool { selector.activity != .idle }
    private var zoom: CGFloat { enclosingScrollView?.magnification ?? 1 }
    private var handleLayout: HandleLayout { HandleLayout(zoom: zoom) }
    private var overflowMask: CGImage?
    private static let ghostAlpha: CGFloat = 0.28
    private let original: SourceImage?
    private var replacement: SourceImage?
    private var source: SourceImage? { replacement ?? original }
    var backups: [WindowSnapshot] = []
    private var coverButton: RoundButton?
    private var selectedSnapshot: WindowSnapshot? {
        guard let clicked = selector.clickedWindow else { return nil }
        return backups.first { $0.frame == clicked }
    }
    // AppKit can redraw a discarded overlay after its session has ended.
    private weak var host: CanvasHost?
    private let toolPreferences: ToolPreferences
    private let editor: AnnotationEditor
    private let textEditor: InlineTextEditor
    /// The toolbar's state and buttons. In a capture they float beside the region; the image editor docks
    /// them in its window instead.
    let toolbar: ToolbarControls
    private let floatingToolbar: FloatingToolbar?
    private var editButton: RoundButton?

    private var mouse = CGPoint.zero
    var colorFormat = PixelColor.Format.hex
    /// Taps a Force Touch trackpad as a drag snaps, felt only while a finger is on it.
    private let haptics: NSHapticFeedbackPerformer

    /// `annotations` start out on the canvas, as when a capture is edited again.
    init(
        _ surface: Surface, host: CanvasHost,
        annotations: [Annotation] = [], haptics: NSHapticFeedbackPerformer = NSHapticFeedbackManager.defaultPerformer
    ) {
        switch surface {
        case let .image(image):
            isOverlay = false
            original = image
            selector = RegionSelector(imageBounds: CGRect(origin: .zero, size: image.pointSize), scale: image.scale)
        case let .overlay(selection, snapshot):
            isOverlay = true
            original = snapshot
            selector = selection
        }
        let scale = selector.scale
        self.haptics = haptics
        self.host = host
        toolPreferences = host.toolPreferences
        editor = AnnotationEditor(
            layout: .standard, preferences: host.toolPreferences, scale: scale,
            document: AnnotationDocument(annotations))
        textEditor = InlineTextEditor(layout: .standard, scale: scale)
        toolbar = ToolbarControls(preferences: host.toolPreferences, offersCaptureActions: isOverlay && original != nil)
        floatingToolbar = isOverlay && original != nil ? FloatingToolbar(controls: toolbar) : nil
        super.init(frame: selector.bounds)
        toolbar.delegate = self
        if let floatingToolbar {
            let button = RoundButton(icon: .edit, tooltip: String(localized: "Edit")) { [weak self] in
                self?.finish(.edit)
            }
            editButton = button
            addSubview(button)
            addSubview(floatingToolbar)
        }
        textEditor.onReturn = { [weak self] in self?.commitText() }
        textEditor.onEscape = { [weak self] in self?.cancelText() }
        textEditor.onResize = { [weak self] in self?.updateCursor() }
        if !isOverlay {
            addTrackingArea(
                NSTrackingArea(
                    rect: .zero,
                    options: [.mouseMoved, .mouseEnteredAndExited, .cursorUpdate, .activeAlways, .inVisibleRect],
                    owner: self, userInfo: nil))
        }
    }

    required init?(coder: NSCoder) { fatalError() }

    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    var document: AnnotationDocument { editor.document }
    private var tool: Tool? { toolbar.tool }
    private var locksRegion: Bool {
        tool != nil || editor.selectedID != nil || textEditor.isActive || editor.currentGesture != nil
    }

    var hasEdits: Bool { !document.isEmpty || textEditor.isActive }

    /// The capture region with its annotations at native resolution, and the region without them, with the
    /// annotations moved to its origin.
    func finishedCapture() -> FinishedCapture? {
        guard let source, let region else { return nil }
        let capture = FinishedCapture(canvas: source, region: region, annotations: document.items)
        if capture == nil { Log.capture.error("failed to compose image") }
        return capture
    }

    private func regionChanged() {
        if selector.clickedWindow == nil { replacement = nil }
        floatingToolbar?.isHidden = isAdjustingRegion
        if isAdjustingRegion {
            editButton?.isHidden = true
            coverButton?.isHidden = true
        }
        if !isAdjustingRegion, isOverlay { positionToolbar() }
        needsDisplay = true
    }

    // MARK: - Mouse

    override func mouseEntered(with event: NSEvent) {
        mouseMoved(with: event)
    }

    override func viewDidMoveToSuperview() {
        super.viewDidMoveToSuperview()
        guard !isOverlay else { return }
        let center = NotificationCenter.default
        center.removeObserver(self, name: NSView.boundsDidChangeNotification, object: nil)
        if let clip = superview as? NSClipView {
            clip.postsBoundsChangedNotifications = true
            center.addObserver(
                self, selector: #selector(viewportChanged), name: NSView.boundsDidChangeNotification, object: clip)
            viewportChanged()
        }
    }

    @objc private func viewportChanged() {
        overflowMask = nil
        if window?.isKeyWindow == true { updateCursor() }
    }

    // In captures the overlay forwards tracked positions. Ignore duplicate events sent to the first responder.
    override func cursorUpdate(with event: NSEvent) {
        guard !isOverlay else { return }
        updateCursor(at: convert(event.locationInWindow, from: nil))
    }

    override func mouseMoved(with event: NSEvent) {
        guard !isOverlay else { return }
        trackPointer(at: convert(event.locationInWindow, from: nil))
    }

    func trackPointer(at point: CGPoint) {
        mouse = point
        updateCursor(at: point)
    }

    override func mouseDown(with event: NSEvent) {
        guard let host, !isAdjustingRegion else { return }
        let p = convert(event.locationInWindow, from: nil)
        mouse = p
        var hit = canvasHit(at: p, flags: event.modifierFlags)
        if textEditor.isActive {
            commitText()
            // Only pick what was visible before committing, but move the updated note with its circle.
            guard case let .annotation(item, _) = hit, let updated = document[item.id] else { return }
            hit = .annotation(updated, nil)
        }
        if window?.firstResponder !== self { window?.makeFirstResponder(self) }
        defer {
            if !isAdjustingRegion { refresh(pointer: p) }
        }
        if event.clickCount == 2 {
            if case let .annotation(picked, nil) = hit {
                switch picked.kind {
                case .text: return beginEditing(text: picked)
                case .numbering: return beginEditing(noteOf: picked, isNew: false)
                default: break
                }
            }
            if floatingToolbar != nil, tool == nil, region?.contains(p) == true {
                return host.finish(.copy, from: self)
            }
        }
        switch hit {
        case let .annotation(picked, handle):
            editor.beginEditing(picked, by: handle, at: p)
        case let .draw(tool):
            editor.select(nil)
            restoreToolBeforeEditing()
            switch tool {
            case .text: textEditor.beginNewText(at: p, style: toolPreferences.text, in: self)
            case .numbering: beginEditing(noteOf: editor.placeNumbering(at: p), isNew: true)
            default: editor.beginDrawing(tool, at: p, constrained: event.modifierFlags.contains(.shift))
            }
        case let .region(action):
            selector.press(at: p, action: action)
            regionChanged()
            updateCursor(at: p)
        case .empty: editor.select(nil)
        }
    }

    override func mouseDragged(with event: NSEvent) {
        let p = convert(event.locationInWindow, from: nil)
        if isAdjustingRegion {
            mouse = p
            selector.drag(to: p)
            regionChanged()
            return
        }
        if !isOverlay { autoscroll(with: event) }  // follow the drag along a long image
        if editor.currentGesture != nil {
            // Annotations may be drawn or dragged past the edge; they're simply clipped.
            mouse = p
            let constrained = event.modifierFlags.contains(.shift), step = editor.angleStep
            editor.drag(to: p, constrained: constrained, handles: handleLayout)
            if constrained, editor.angleStep != step {  // ⇧ snapped it to the next 45° or 15°
                haptics.perform(.alignment, performanceTime: .drawCompleted)
            }
            if case .reshaping = editor.currentGesture { updateCursor(at: p) }  // follows the turning annotation
            scheduleSnap(at: p)
        }
        needsDisplay = true
    }

    override func mouseUp(with event: NSEvent) {
        let release = convert(event.locationInWindow, from: nil)
        if isAdjustingRegion {
            mouse = release
            if selector.release(at: release) { floatingToolbar?.resetPlacement() }
            regionChanged()
            updateCursor(at: release)
            return
        }
        guard editor.currentGesture != nil else { return }
        cancelSnap()
        editor.endGesture(at: release, constrained: event.modifierFlags.contains(.shift), handles: handleLayout)
        mouse = release
        refresh(pointer: release)
    }

    /// How long a pen stroke has to stay put before it snaps to the shape it draws.
    private static let snapDelay: TimeInterval = 0.5
    private var holdTimer: Timer?
    /// Where the stroke was when the snap was last armed; small wobbles don't count as movement.
    private var holdOrigin: CGPoint?

    /// A pause snaps a pen stroke to a shape. Moving a few points releases it and restarts the timer.
    private func scheduleSnap(at p: CGPoint) {
        guard tool == .pen, editor.currentGesture == .drawing else { return }
        if let origin = holdOrigin, origin.distance(to: p) < 4 { return }
        holdOrigin = p
        editor.clearSnappedStroke()
        holdTimer?.invalidate()
        let timer = Timer(timeInterval: Self.snapDelay, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.recognizeHeldStroke() }
        }
        RunLoop.main.add(timer, forMode: .common)
        holdTimer = timer
    }

    private func cancelSnap() {
        holdTimer?.invalidate()
        holdTimer = nil
        holdOrigin = nil
    }

    /// Snaps the stroke being drawn, as the timer does after a pause.
    func recognizeHeldStroke() {
        editor.snapHeldStroke()
        if editor.snappedGhost != nil { haptics.perform(.generic, performanceTime: .drawCompleted) }
        needsDisplay = true
    }

    // MARK: - Hit testing and cursors

    /// AppKit dispatches clicks to subviews first. This describes only the canvas underneath.
    private enum CanvasHit {
        case empty
        case annotation(Annotation, AnnotationHandle?)
        case draw(Tool)
        case region(RegionSelector.Activity)

        var cursor: NSCursor {
            switch self {
            case .empty: .arrow
            case let .region(action): action.cursor
            case .annotation(_, nil): .openHand
            case let .annotation(item, handle?): Handles.cursor(for: handle, of: item)
            case .draw(.text): .iBeam
            case .draw: .crosshair
            }
        }
    }

    private func canvasHit(at point: CGPoint, flags: NSEvent.ModifierFlags) -> CanvasHit {
        guard let region else { return .empty }
        // Handles can extend into the gutter. Elsewhere, marks take priority over moving the region.
        var regionAction: RegionSelector.Activity?
        if !locksRegion {
            let frame = RegionChrome.Border.selection.path(for: region, bounds: selector.bounds, zoom: zoom)
            let action = selector.action(at: point, handleFrame: frame, layout: handleLayout)
            if case .resizing = action { return .region(action) }
            if selector.bounds.contains(point) { regionAction = action }
        }
        if let selected = editor.selected {
            let handles = handleLayout
            let rotate = editor.showsRotationHandle(optionDown: flags.contains(.option))
            let positions = selected.handlePositions(in: handles, showRotation: rotate)
            if let handle = handles.nearest(to: point, among: positions) { return .annotation(selected, handle) }
        }
        let selected = editor.selected.flatMap { editor.layout.contains($0, point) ? $0 : nil }
        let inside = region.contains(point)
        if let selected, selected.layer != .spotlight || !inside {
            return .annotation(selected, nil)
        }
        if inside {
            let target = textEditor.target
            let picked = editor.pickableAnnotation(
                at: point, drawingTool: drawingTool, hiding: target?.textID, withoutNote: target?.numberingID)
            // A selected spotlight yields to marks inside it, but still wins over other openings.
            if let selected, picked?.layer != .mark { return .annotation(selected, nil) }
            if let picked { return .annotation(picked, nil) }
        }
        if let regionAction { return .region(regionAction) }
        guard !textEditor.isActive, let drawingTool, selector.bounds.contains(point) else { return .empty }
        if !inside && (drawingTool == .text || drawingTool == .numbering) { return .empty }
        return .draw(drawingTool)
    }

    private var dragCursor: NSCursor? {
        switch editor.currentGesture {
        case .moving: return .closedHand
        case let .reshaping(handle):
            return editor.annotationWithHandles.map { Handles.cursor(for: handle, of: $0) }
        case .drawing: return .crosshair
        case nil: return nil
        }
    }

    /// After a tool or viewport change the last canvas-space mouse position may be stale.
    func updateCursor(at point: CGPoint? = nil, flags: NSEvent.ModifierFlags = NSEvent.modifierFlags) {
        guard let window, host != nil else { return }
        let p = point ?? convert(window.mouseLocationOutsideOfEventStream, from: nil)
        guard visibleRect.contains(p) else { return }
        let cursor: NSCursor
        if let dragCursor = selector.activity.dragCursor ?? dragCursor {
            cursor = dragCursor
        } else if let target = hitTest(convert(p, to: superview)), target !== self {
            cursor = target is NSTextView ? .iBeam : .arrow
        } else {
            cursor = canvasHit(at: p, flags: flags).cursor
        }
        if NSCursor.current !== cursor { cursor.set() }
    }

    // MARK: - Text

    private func beginEditing(text annotation: Annotation) {
        editor.select(nil)
        textEditor.beginEditing(text: annotation, in: self)
    }

    private func beginEditing(noteOf numbering: Annotation, isNew: Bool) {
        editor.select(nil)
        textEditor.beginEditing(noteOf: numbering, isNew: isNew, in: self)
    }

    private func commitText() {
        switch textEditor.end() {
        case let .text(text, id)?:
            editor.commitText(text, replacing: id)
        case let .note(note, id, isNew)?:
            if let numbering = document[id] { editor.updateNumbering(numbering.withNote(note), isNew: isNew) }
        case nil:
            return
        }
        refresh()
    }

    /// Discards the typing: re-edited text and notes stay as they were, a new numbering stays without a note.
    private func cancelText() {
        textEditor.end()
        refresh()
    }

    // MARK: - Toolbar

    /// Restoring nil returns to selection mode, distinct from having nothing to restore.
    private enum ToolRestoreState {
        case inactive, restore(Tool?)
    }
    private var toolRestore: ToolRestoreState = .inactive

    /// Selecting an existing annotation temporarily shows its tool, not the next drawing tool.
    private var drawingTool: Tool? {
        switch toolRestore {
        case .inactive: tool
        case let .restore(previous): previous
        }
    }

    /// Brings the toolbar in line with the canvas after a change: the tool and style of whatever is being
    /// edited (one state, so the toolbar always shows the edited item's own size and color), undo / redo,
    /// and whether a scrolling capture is still possible.
    private func refresh(pointer: CGPoint? = nil) {
        if let (tool, style) = editedStyle {
            if case .inactive = toolRestore { toolRestore = .restore(toolbar.tool) }
            toolPreferences.setStyle(style, for: tool)
            if toolbar.tool != tool { toolbar.setTool(tool) }
        } else {
            restoreToolBeforeEditing()
        }
        toolbar.refreshOptions()
        toolbar.setHistory(canUndo: document.canUndo, canRedo: document.canRedo)
        toolbar.setScrollingCaptureEnabled(!hasEdits)  // annotations can't follow a scrolling capture
        positionToolbar()
        updateCursor(at: pointer)
        needsDisplay = true
    }

    /// Back to the tool picked before editing, once nothing is being edited.
    private func restoreToolBeforeEditing() {
        guard editedStyle == nil, case let .restore(tool) = toolRestore else { return }
        toolRestore = .inactive
        if toolbar.tool != tool { toolbar.setTool(tool) }
    }

    /// The tool and look of what's being typed or the selected annotation.
    private var editedStyle: (Tool, ToolStyle)? {
        switch textEditor.target {
        case let .note(id, _):
            guard case let .numbering(numbering)? = document[id]?.kind else { return nil }
            return (.numbering, .numbering(numbering.style))
        case .newText, .text:
            return textEditor.textStyle.map { (.text, .text($0)) }
        case nil:
            guard let selected = editor.selected else { return nil }
            return (selected.tool, selected.toolStyle(basedOn: toolPreferences.style(for: selected.tool)))
        }
    }

    private func toggleCover() {
        guard let original, let snapshot = selectedSnapshot else { return }
        if replacement != nil {
            replacement = nil
        } else {
            guard let ctx = ImageComposer.bitmap(source: original, region: bounds) else { return }
            ctx.setBlendMode(.copy)
            ctx.draw(snapshot.image, in: snapshot.frame)
            guard let image = ctx.makeImage() else { return }
            replacement = SourceImage(image: image, pointSize: original.pointSize)
        }
        positionToolbar()
        needsDisplay = true
    }

    private func updateCoverButton() {
        guard selectedSnapshot != nil else {
            coverButton?.removeFromSuperview()
            coverButton = nil
            return
        }
        let title =
            replacement == nil ? String(localized: "Show Only This Window") : String(localized: "Restore Original View")
        let icon: IconName = replacement == nil ? .hideOverlap : .showOverlap
        if let coverButton {
            coverButton.update(icon: icon, tooltip: title)
        } else {
            let button = RoundButton(icon: icon, tooltip: title) { [weak self] in self?.toggleCover() }
            addSubview(button)
            coverButton = button
        }
    }

    func positionToolbar() {
        guard let floatingToolbar else {
            host?.toolbarDidChange(in: self)  // the host docks it
            return
        }
        guard let region else { return }
        floatingToolbar.position(near: region, in: bounds)
        guard let editButton else { return }
        updateCoverButton()
        var size = editButton.frame.size
        if coverButton != nil { size.width += size.width + 8 }
        guard !isAdjustingRegion, editor.currentGesture == nil, !textEditor.isActive,
            let frame = RegionChrome.editButtonFrame(
                size: size, near: region, scale: selector.scale, in: bounds,
                avoiding: floatingToolbar.frame)
        else {
            editButton.isHidden = true
            coverButton?.isHidden = true
            return
        }
        coverButton?.setFrameOrigin(frame.origin)
        coverButton?.isHidden = false
        editButton.setFrameOrigin(CGPoint(x: frame.maxX - editButton.frame.width, y: frame.minY))
        editButton.isHidden = false
    }

    // MARK: - Keyboard

    override func keyDown(with event: NSEvent) {
        guard let host else { return }
        let command = event.modifierFlags.contains(.command)
        let shift = event.modifierFlags.contains(.shift)
        // Keep the drag in control of the region. Escape and magnifier color picking stay available.
        if isAdjustingRegion, event.keyCode != KeyCode.escape, event.keyCode != KeyCode.c || command { return }
        switch event.keyCode {
        case KeyCode.delete, KeyCode.forwardDelete:
            editor.deleteSelection()
            refresh()
        case KeyCode.escape:
            if editor.selectedID != nil {
                editor.select(nil)
                refresh()
            } else if isOverlay {
                host.cancel()  // in the editor Esc never throws the image away
            }
        case KeyCode.return, KeyCode.keypadEnter:
            finish(.copy)
        case KeyCode.c where command:
            finish(.copy)
        case KeyCode.c:
            source?.copyColor(at: mouse, format: colorFormat)
        case KeyCode.s where command:
            finish(.save)
        case KeyCode.p where command:
            finish(.pin)
        case KeyCode.z where command:  // ⌘Z / ⇧⌘Z
            shift ? editor.redo() : editor.undo()
            refresh()
        case KeyCode.leftArrow, KeyCode.rightArrow, KeyCode.downArrow, KeyCode.upArrow:
            guard !locksRegion, let delta = selector.arrowDelta(for: event) else { return }
            selector.nudge(by: delta)
            regionChanged()
            updateCursor()
        default:
            let shortcut = Tool.allCases.first { $0.keyCode == event.keyCode }
            guard event.modifierFlags.isDisjoint(with: [.command, .control, .option, .shift, .function]),
                shortcut != nil || event.keyCode == KeyCode.v
            else { return super.keyDown(with: event) }
            guard !event.isARepeat, !textEditor.isActive, editor.currentGesture == nil
            else { return }
            if shortcut == .mosaic, source == nil { return }
            toolbar.select(shortcut)
        }
    }

    override func flagsChanged(with event: NSEvent) {
        let isShiftKey = [KeyCode.leftShift, KeyCode.rightShift].contains(event.keyCode)
        if isShiftKey, event.modifierFlags.contains(.shift) {  // pressed, not released
            colorFormat.toggle()
            needsDisplay = true
        }
        if editor.selected?.canRotate == true {
            needsDisplay = true
            updateCursor(flags: event.modifierFlags)
        }
        super.flagsChanged(with: event)
    }

    func finish(_ action: OutputAction) {
        if source != nil { host?.finish(action, from: self) }
    }

    // MARK: - Drawing

    var isShowingMagnifier: Bool {
        isOverlay && original != nil && selector.activity.showsMagnifier && bounds.contains(mouse)
    }

    private func overflow(in region: CGRect) -> AnnotationRenderer.Overflow {
        // Long images only need a mask for the visible part of the document.
        let area = selector.bounds.intersection(visibleRect)
        guard !area.isEmpty, !region.contains(area) else { return .none }
        let active = editor.activeAnnotation?.id
        guard isAdjustingRegion || (active != nil && active != textEditor.target?.textID) else { return .none }
        let maskBounds = area.pixelAligned(scale: selector.scale)
        if overflowMask == nil {
            overflowMask = RegionChrome.selectionMask(
                region: region, bounds: maskBounds, scale: selector.scale, outsideAlpha: Self.ghostAlpha)
        }
        guard let mask = overflowMask else { return .none }
        if !isAdjustingRegion, let active { return .annotation(active, mask: mask, bounds: maskBounds) }
        return .all(mask: mask, bounds: maskBounds)
    }

    override func draw(_ dirtyRect: NSRect) {
        guard host != nil, let ctx = NSGraphicsContext.current?.cgContext else { return }
        if let replacement {
            // Transparent parts of an isolated window must not reveal the original obstruction.
            ctx.setFillColor(NSColor.windowBackgroundColor.cgColor)
            ctx.fill(dirtyRect)
            drawSourceImage(replacement, in: dirtyRect, ctx)
        }
        if !isOverlay, let source { drawSourceImage(source, in: dirtyRect, ctx) }
        Dimming.draw(in: ctx, bounds: selector.bounds, excluding: region)
        if let region {
            drawAnnotations(in: region, context: ctx)
            RegionChrome.drawSelection(selector, locked: locksRegion, zoom: zoom, in: ctx)
        }
        if isShowingMagnifier, let source {
            Magnifier.draw(in: ctx, mouse: mouse, bounds: bounds, source: source, colorFormat: colorFormat)
        }
    }

    private func drawAnnotations(in region: CGRect, context ctx: CGContext) {
        let renderer = AnnotationRenderer(source: source, region: region, layout: editor.layout)
        let annotations = editor.displayedAnnotations
        if let ghost = editor.snappedGhost {
            ctx.saveGState()
            ctx.setAlpha(Self.ghostAlpha)
            renderer.draw([ghost], in: ctx)
            ctx.restoreGState()
        }
        renderer.draw(
            annotations, in: ctx, hiding: textEditor.target?.textID,
            withoutNote: textEditor.target?.numberingID, selected: editor.selectedID,
            overflow: annotations.isEmpty ? .none : overflow(in: region))
        if let annotation = editor.annotationWithHandles {
            let rotate = editor.showsRotationHandle(optionDown: NSEvent.modifierFlags.contains(.option))
            Handles.drawSelection(
                of: annotation, handles: handleLayout, showRotation: rotate, layout: editor.layout, in: ctx)
        }
    }

    /// Editor mode draws the image itself, only the dirty part: a long image can exceed the largest
    /// layer or texture.
    private func drawSourceImage(_ source: SourceImage, in rect: CGRect, _ ctx: CGContext) {
        let s = source.scale
        let pixels = CGRect(
            x: floor(rect.minX * s), y: floor((source.pointSize.height - rect.maxY) * s),
            width: ceil(rect.width * s) + 1, height: ceil(rect.height * s) + 1
        )
        .intersection(CGRect(x: 0, y: 0, width: source.image.width, height: source.image.height))
        guard !pixels.isNull, let tile = source.image.cropping(to: pixels) else { return }
        ctx.interpolationQuality = .none
        ctx.draw(
            tile,
            in: CGRect(
                x: pixels.minX / s, y: source.pointSize.height - pixels.maxY / s,
                width: pixels.width / s, height: pixels.height / s))
    }
}

// MARK: - ToolbarDelegate

extension CanvasView: ToolbarDelegate {
    func toolbar(didSelect tool: Tool?) {
        toolRestore = .inactive  // a tool picked by hand stays
        commitText()
        // Picking another tool ends editing, so there's never a second "current" style.
        if let selected = editor.selected, selected.tool != tool { editor.select(nil) }
        refresh()
    }

    func toolbar(didTrigger action: ToolbarAction) {
        guard let host else { return }
        if case .scrollingCapture = action, hasEdits { return }
        commitText()
        switch action {
        case .undo: editor.undo()
        case .redo: editor.redo()
        case .cancel: return host.cancel()
        case let .output(output): return host.finish(output, from: self)
        case .scrollingCapture: return host.startScrollingCapture(from: self)
        }
        refresh()
    }

    func toolbarDidResize() {
        positionToolbar()
    }

    /// A choice in the option row becomes the tool's default and restyles whatever is being edited, as one
    /// undoable step.
    func toolbar(didChange style: ToolStyle, for tool: Tool) {
        toolPreferences.setStyle(style, for: tool)
        switch (textEditor.target, style) {
        case (let .note(id, isNew)?, .numbering):
            guard let numbering = document[id] else { break }
            let restyled = numbering.restyled(style)
            editor.updateNumbering(restyled, isNew: isNew)
            textEditor.restyleNote(of: restyled)
        case (.newText?, let .text(textStyle)), (.text?, let .text(textStyle)):
            textEditor.restyleText(textStyle)
        default:
            if editor.selected?.tool == tool { editor.restyleSelection(style) }
        }
        refresh()
    }
}
