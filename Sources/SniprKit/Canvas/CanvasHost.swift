/// Hosts decide how to deliver an edited image and where to place a docked toolbar.
protocol CanvasHost: AnyObject {
    var toolPreferences: ToolPreferences { get }
    func finish(_ action: OutputAction, from view: CanvasView)
    func cancel()
    func startScrollingCapture(from view: CanvasView)
    func toolbarDidChange(in view: CanvasView)
}

extension CanvasHost {
    func startScrollingCapture(from view: CanvasView) {}
    func toolbarDidChange(in view: CanvasView) {}
}
