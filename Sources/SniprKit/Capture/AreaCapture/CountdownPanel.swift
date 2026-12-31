import AppKit

/// Counts down to a delayed capture at the top of the screen. Clicking it cancels; it never takes the
/// keyboard, so the app underneath stays usable while the user gets it ready.
final class CountdownPanel: NSPanel {
    private enum Layout {
        static let width: CGFloat = 116
        static let height: CGFloat = 56
        static let top: CGFloat = 28  // below the menu bar
    }

    /// The count reached zero.
    var onFinish: (() -> Void)?
    /// Clicked.
    var onCancel: (() -> Void)?

    private let number = NSTextField(labelWithString: "")
    private var left: Int
    private var timer: Timer?

    init(seconds: Int) {
        left = max(1, seconds)
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        level = .statusBar
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        isReleasedWhenClosed = false
        animationBehavior = .none
        hidesOnDeactivate = false
        buildContent()
    }

    private func buildContent() {
        let surface = ClickView { [weak self] in self?.cancel() }
        surface.wantsLayer = true
        surface.layer?.backgroundColor = NSColor.black.withAlphaComponent(0.8).cgColor
        surface.layer?.setContinuousCorners(radius: 12)
        contentView = surface

        number.font = .monospacedDigitSystemFont(ofSize: 24, weight: .semibold)
        number.textColor = .white
        number.alignment = .center
        number.frame = CGRect(x: 0, y: 22, width: Layout.width, height: 26)
        surface.addSubview(number)

        let caption = NSTextField(labelWithString: String(localized: "Click to cancel"))
        caption.font = .systemFont(ofSize: 10, weight: .regular)
        caption.textColor = NSColor.white.withAlphaComponent(0.65)
        caption.alignment = .center
        caption.frame = CGRect(x: 0, y: 7, width: Layout.width, height: 13)
        surface.addSubview(caption)
    }

    /// Shows the countdown at the top of the screen with the pointer and starts counting.
    func show() {
        let mouse = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { $0.frame.contains(mouse) } ?? NSScreen.main
        guard let visible = screen?.visibleFrame else { return cancel() }
        setFrame(
            CGRect(
                x: (visible.midX - Layout.width / 2).rounded(), y: visible.maxY - Layout.top - Layout.height,
                width: Layout.width, height: Layout.height),
            display: false)
        number.stringValue = "\(left)"
        orderFrontRegardless()
        let timer = Timer(timeInterval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }  // the timer runs on the main run loop
        }
        // Common modes: the count keeps going while a menu or a drag holds the run loop.
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    override func close() {
        stopTimer()
        super.close()
    }

    private func tick() {
        left -= 1
        if left > 0 {
            number.stringValue = "\(left)"
        } else {
            stopTimer()
            onFinish?()
        }
    }

    private func cancel() {
        stopTimer()
        onCancel?()
    }

    private func stopTimer() {
        timer?.invalidate()
        timer = nil
    }
}

/// Takes a click without the panel becoming key, with a pointing hand over it.
private final class ClickView: NSView {
    private let onClick: () -> Void

    init(onClick: @escaping () -> Void) {
        self.onClick = onClick
        super.init(frame: .zero)
    }

    required init?(coder: NSCoder) { fatalError() }

    override func mouseDown(with event: NSEvent) { onClick() }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func resetCursorRects() { addCursorRect(bounds, cursor: .pointingHand) }
}
