import CoreGraphics

/// A region in display or image points, measured from the bottom left of the full source.
/// Screen selection also supports hovering over windows and selecting one with a click.
public struct RegionSelector {
    /// The full source, excluding any gutter around an image.
    public let bounds: CGRect
    /// On-screen windows, front to back, in this screen's coordinates.
    private typealias WindowFrame = (full: CGRect, visible: CGRect)
    private var windowFrames: [WindowFrame]
    private let selectsDesktop: Bool
    /// Source pixels per point, independent of the editor magnification.
    public let scale: CGFloat

    public private(set) var clickedWindow: CGRect?
    public private(set) var region: CGRect? {
        // Only a fresh click can restore window selection, even if a drag returns to its origin.
        didSet {
            if region != oldValue { clickedWindow = nil }
        }
    }
    /// The window or desktop highlighted during the initial screen selection.
    public private(set) var hoveredWindow: CGRect?
    public private(set) var activity = Activity.idle
    private var referencePixel = CGRect.zero
    private var originalRegion = CGRect.zero

    public enum Activity: Equatable {
        case idle, creating, moving
        case resizing(ResizeHandle)
    }

    public init(bounds: CGRect, windowFrames: [CGRect], scale: CGFloat = 1, selectsDesktop: Bool = true) {
        self.selectsDesktop = selectsDesktop
        self.scale = scale
        self.bounds = bounds
        self.windowFrames = Self.pixelAligned(windowFrames, within: bounds, scale: scale)
    }

    /// An editor starts with the whole image selected. Clicking the shade keeps the previous crop.
    public init(imageBounds: CGRect, scale: CGFloat) {
        self.init(bounds: imageBounds, windowFrames: [], scale: scale, selectsDesktop: false)
        region = imageBounds
    }

    public mutating func reset() {
        region = nil
        hoveredWindow = nil
        activity = .idle
    }

    /// A live desktop may change while hovering. A confirmed region stays fixed.
    public mutating func updateWindows(_ frames: [CGRect]) {
        guard region == nil else { return }
        windowFrames = Self.pixelAligned(frames, within: bounds, scale: scale)
    }

    // MARK: Hover

    public mutating func hover(at p: CGPoint) {
        hoveredWindow = region == nil ? window(at: p) : nil
    }

    /// The cursor left this screen.
    public mutating func endHover() {
        if region == nil { hoveredWindow = nil }
    }

    // MARK: Gestures

    public func action(at p: CGPoint, handleFrame: CGRect? = nil, layout: HandleLayout = .init()) -> Activity {
        guard let region else { return .creating }
        if let handle = layout.nearest(to: p, among: layout.positions(in: handleFrame ?? region)) {
            return .resizing(handle)
        }
        return region.contains(p) ? .moving : .creating
    }

    public mutating func press(at p: CGPoint, action: Activity) {
        referencePixel = bounds.pixelRect(at: p, scale: scale)
        activity = action
        originalRegion = region ?? .zero
        if action == .creating { region = nil }
    }

    public mutating func drag(to p: CGPoint) {
        let pixel = bounds.pixelRect(at: p, scale: scale)
        let dx = pixel.minX - referencePixel.minX, dy = pixel.minY - referencePixel.minY
        switch activity {
        case .idle:
            break
        case .creating:
            // Staying in the starting pixel is a click. Once a drag starts, it stays a drag.
            guard region != nil || pixel != referencePixel else { return }
            region = minimumRegion(referencePixel.union(pixel), fixed: referencePixel.origin)
            hoveredWindow = nil
        case .moving:
            region = originalRegion.offsetBy(dx: dx, dy: dy).clamped(to: bounds)
        case let .resizing(handle):
            // Follow only axes that moved since the last event. Clicking a handle keeps its grab offset;
            // dragging back over it still targets the pixel under the pointer.
            referencePixel = pixel
            let fixed = ResizeHandle(dx: -handle.dx, dy: -handle.dy).point(in: originalRegion)
            let span = minimumRegion(pixel.union(CGRect(origin: fixed, size: .zero)), fixed: fixed)
            var rect = region ?? originalRegion
            if handle.dx != 0, dx != 0 {
                rect.origin.x = span.minX
                rect.size.width = span.width
            }
            if handle.dy != 0, dy != 0 {
                rect.origin.y = span.minY
                rect.size.height = span.height
            }
            region = rect
        }
    }

    /// Keep both dimensions at least one point without rounding larger selections to whole points.
    private func minimumRegion(_ rect: CGRect, fixed: CGPoint) -> CGRect {
        var result = rect
        if rect.width < 1 {
            if rect.maxX == fixed.x { result.origin.x = fixed.x - 1 }
            result.size.width = 1
        }
        if rect.height < 1 {
            if rect.maxY == fixed.y { result.origin.y = fixed.y - 1 }
            result.size.height = 1
        }
        return result.clamped(to: bounds)
    }

    /// A click outside the region selects a window or desktop when available, otherwise it keeps the old region.
    /// Returns whether a new region was selected.
    public mutating func release(at p: CGPoint) -> Bool {
        let created = activity == .creating
        drag(to: p)
        if created, region == nil {
            let match = windowFrames.first { $0.visible.contains(p) }
            region = match?.visible ?? (selectsDesktop ? bounds : nil)
            clickedWindow = match?.full
        }
        if let region {
            let aligned = region.pixelAligned(scale: scale).intersection(bounds)
            self.region = aligned.isEmpty ? (created ? nil : originalRegion) : aligned
        }
        hoveredWindow = nil
        activity = .idle
        if created, region == nil, !originalRegion.isEmpty {
            region = originalRegion
            return false
        }
        return created && region != nil
    }

    /// Moves the region within the source bounds (arrow keys).
    public mutating func nudge(by d: CGPoint) {
        let d = d.pixelAligned(scale: scale)
        region = region?.offsetBy(dx: d.x, dy: d.y).clamped(to: bounds)
    }

    private func window(at p: CGPoint) -> CGRect? {
        windowFrames.first { $0.visible.contains(p) }?.visible ?? (selectsDesktop ? bounds : nil)
    }

    private static func pixelAligned(_ frames: [CGRect], within bounds: CGRect, scale: CGFloat) -> [WindowFrame] {
        frames.compactMap { frame in
            let clipped = frame.intersection(bounds)
            guard !clipped.isNull, !clipped.isEmpty else { return nil }
            return (frame, clipped.pixelAligned(scale: scale).intersection(bounds))
        }
    }
}
