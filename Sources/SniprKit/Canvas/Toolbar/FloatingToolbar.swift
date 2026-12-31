import AppKit
import CoreGraphics

/// The capture toolbar and the active tool's options, stacked above or below the selection.
final class FloatingToolbar: NSView {
    private static let rowGap: CGFloat = 6
    private var lastDragPoint: CGPoint?
    private var manualOrigin: CGPoint?
    private var optionsBelow = true
    private let controls: ToolbarControls
    private let mainSurface: ToolbarSurface
    private let optionsSurface: ToolbarSurface

    init(controls: ToolbarControls) {
        self.controls = controls
        let mainRow = ToolbarRow(controls.toolItems + [.separator] + controls.actionItems)
        mainSurface = ToolbarSurface(row: mainRow)
        optionsSurface = ToolbarSurface(row: controls.optionsRow)
        super.init(frame: .zero)
        addSubview(mainSurface)
        addSubview(optionsSurface)
    }

    required init?(coder: NSCoder) { fatalError() }

    /// A manual placement belongs to the current selection, including moves and resizes.
    func resetPlacement() {
        manualOrigin = nil
    }

    /// Anchor the main row first. Opening options can flip their direction, not move the tools.
    func position(near region: CGRect, in bounds: CGRect) {
        let origin: CGPoint
        if let manualOrigin {
            origin = manualOrigin
        } else {
            let placement = ToolbarPlacement(toolbarSize: mainSurface.frame.size, region: region, bounds: bounds)
            origin = placement.origin
            optionsBelow = placement.optionsBelow
        }

        let main = CGRect(origin: origin, size: mainSurface.frame.size)
        let showsOptions = controls.tool != nil
        optionsSurface.isHidden = !showsOptions
        let step = showsOptions ? ToolbarRow.height + Self.rowGap : 0
        if main.minY - step < bounds.minY { optionsBelow = false }
        if main.maxY + step > bounds.maxY { optionsBelow = true }

        optionsSurface.setFrameSize(controls.optionsRow.frame.size)
        let width = max(main.width, showsOptions ? optionsSurface.frame.width : 0)
        setFrameSize(NSSize(width: width, height: main.height + step))
        let mainX = min(width - main.width, main.minX - bounds.minX)
        mainSurface.setFrameOrigin(CGPoint(x: mainX, y: optionsBelow ? step : 0))
        optionsSurface.setFrameOrigin(CGPoint(x: width - optionsSurface.frame.width, y: optionsBelow ? 0 : step))
        placeMainRow(at: origin, in: bounds)
    }

    private func move(by delta: CGPoint) {
        guard let bounds = superview?.bounds else { return }
        let origin = convert(mainSurface.frame.origin, to: superview)
        placeMainRow(at: CGPoint(x: origin.x + delta.x, y: origin.y + delta.y), in: bounds)
        manualOrigin = convert(mainSurface.frame.origin, to: superview)
    }

    private func placeMainRow(at point: CGPoint, in bounds: CGRect) {
        let x = point.x - mainSurface.frame.minX
        let y = point.y - mainSurface.frame.minY
        setFrameOrigin(
            CGPoint(
                x: max(bounds.minX, min(x, bounds.maxX - frame.width)),
                y: max(bounds.minY, min(y, bounds.maxY - frame.height))))
    }

    // The transparent gap between rows still belongs to the canvas.
    override func hitTest(_ point: NSPoint) -> NSView? {
        let hit = super.hitTest(point)
        if hit is ToolbarRow || hit is ToolbarSurface || hit is SeparatorView { return self }
        return hit === self ? nil : hit
    }

    override var mouseDownCanMoveWindow: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func mouseDown(with event: NSEvent) {
        lastDragPoint = event.locationInWindow
    }

    override func mouseDragged(with event: NSEvent) {
        guard let lastDragPoint else { return }
        let point = event.locationInWindow
        self.lastDragPoint = point
        move(by: CGPoint(x: point.x - lastDragPoint.x, y: point.y - lastDragPoint.y))
    }

    override func mouseUp(with event: NSEvent) {
        lastDragPoint = nil
    }
}

/// Where the main row goes: below the capture region if it fits, else above it, else inside the
/// region near its bottom. Align with the corresponding edge of the visible selection border.
struct ToolbarPlacement: Equatable {
    var origin: CGPoint
    /// Preferred side for options, subject to available screen space.
    var optionsBelow: Bool

    static let gap: CGFloat = 8

    init(toolbarSize size: CGSize, region: CGRect, bounds: CGRect) {
        let border = RegionChrome.Border.selection.width
        let outer = region.insetBy(dx: -border, dy: -border).intersection(bounds)
        let below = outer.minY - Self.gap - size.height
        let above = outer.maxY + Self.gap
        optionsBelow = below >= bounds.minY
        var right = outer.maxX
        let y: CGFloat
        if optionsBelow {
            y = below
        } else if above + size.height <= bounds.maxY {
            y = above
        } else {
            right -= border
            y = outer.minY + border + Self.gap
        }
        origin = CGPoint(x: max(bounds.minX, right - size.width), y: y)
    }
}
