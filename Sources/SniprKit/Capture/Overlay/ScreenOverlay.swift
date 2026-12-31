import AppKit

/// One selection across all displays. Hover follows the pointer; an edited region keeps the keyboard.
final class ScreenOverlay: NSObject {
    private var windows: [ScreenOverlayWindow] = []
    private(set) weak var activeView: OverlayView?
    private(set) weak var hoveredView: OverlayView?
    private(set) var refreshLiveWindows: (@MainActor () -> Void)?
    private var refreshTimer: Timer?
    private var releaseEscape: (() -> Void)?
    var onSelection: ((OverlayView) -> Void)?
    var onCancel: (() -> Void)?
    var closesAfterCopyingColor = false

    func showFrozen(_ snapshots: [ScreenSnapshot], windowRects: [CGRect], backups: [WindowSnapshot]) {
        windows = snapshots.map { snapshot in
            let source = SourceImage(image: snapshot.image, pointSize: snapshot.frame.size)
            let view = OverlayView(screen: snapshot.screen, owner: self, source: source, windowRects: windowRects)
            view.backups = backups.filter { $0.frame.intersects(snapshot.frame) }.map { $0.local(to: snapshot.screen) }
            return ScreenOverlayWindow(view: view)
        }
        NSApp.activate(ignoringOtherApps: true)
        present()
    }

    /// Live picking doesn't activate Snipr, so Escape must also work in the foreground app.
    func showLive(hotKeys: HotKeyCenter) {
        let escape = hotKeys.register(KeyCombo(keyCode: UInt32(KeyCode.escape), modifiers: 0)) { [weak self] in
            self?.cancel()
        }
        if let escape { releaseEscape = { hotKeys.unregister(escape) } }
        let views = NSScreen.screens.map { OverlayView(screen: $0, owner: self) }
        trackLiveWindows(in: views)
        windows = views.map(ScreenOverlayWindow.init)
        present()
    }

    /// One window list per tick for all displays, independent of pointer movement.
    func trackLiveWindows(
        in views: [OverlayView],
        visibleWindows: @escaping @MainActor () -> [WindowDetector.WindowInfo] = WindowDetector.visibleWindows
    ) {
        refreshTimer?.invalidate()
        let refresh = { @MainActor in
            let pid = ProcessInfo.processInfo.processIdentifier
            let frames = visibleWindows().filter { $0.ownerPID != pid }.map(\.bounds)
            for view in views { view.updateWindows(frames) }
        }
        refreshLiveWindows = refresh
        refresh()
        refreshTimer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] timer in
            guard let self else { return timer.invalidate() }
            MainActor.assumeIsolated {
                if self.activeView?.isSelecting != true, self.activeView?.region == nil { self.refreshLiveWindows?() }
            }
        }
    }

    private func present() {
        guard let first = windows.first else { return cancel() }
        NotificationCenter.default.addObserver(
            self, selector: #selector(cancel), name: NSApplication.didChangeScreenParametersNotification, object: nil)
        windows.forEach { $0.orderFrontRegardless() }
        let key = windows.first { $0.frame.contains(NSEvent.mouseLocation) } ?? first
        key.makeKeyAndOrderFront(nil)
        key.makeFirstResponder(key.overlay)
        key.overlay.refreshHover()
    }

    func activate(_ view: OverlayView) {
        if activeView !== view { activeView?.resetSelection() }
        activeView = view
        hover(view)
        view.window?.makeKey()
        view.window?.makeFirstResponder(view)
    }

    func hover(_ view: OverlayView) {
        guard hoveredView !== view else { return }
        hoveredView?.dropHover()
        hoveredView = view
        guard activeView?.region == nil, let window = view.window, !window.isKeyWindow else { return }
        window.makeKey()
        window.makeFirstResponder(view)
    }

    func hide() { windows.forEach { $0.orderOut(nil) } }

    func restore(focusing view: NSView) {
        windows.forEach { $0.orderFrontRegardless() }
        view.window?.makeKeyAndOrderFront(nil)
        view.window?.makeFirstResponder(view)
    }

    @objc func cancel() {
        let notify = onCancel
        close()
        notify?()
    }

    /// Release Escape before the next session acquires it, but keep the shade through the handoff.
    func close(handoff: () -> Void = {}) {
        refreshTimer?.invalidate()
        refreshTimer = nil
        refreshLiveWindows = nil
        onCancel = nil
        onSelection = nil
        hoveredView?.dropHover()
        hoveredView = nil
        activeView = nil
        releaseEscape?()
        releaseEscape = nil
        NotificationCenter.default.removeObserver(self)
        handoff()
        hide()
        windows.removeAll()
    }
}
