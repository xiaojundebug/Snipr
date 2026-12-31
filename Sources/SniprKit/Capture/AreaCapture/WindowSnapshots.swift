import AppKit
@preconcurrency import ScreenCaptureKit
import SniprCore

/// Independent images live only for the current frozen selection.
struct WindowSnapshot {
    let frame: CGRect
    let image: CGImage

    func local(to screen: NSScreen) -> Self {
        Self(frame: frame.offsetBy(dx: -screen.frame.minX, dy: -screen.frame.minY), image: image)
    }

    /// The same rectangles, in the same order, determine which windows can be clicked.
    static func partiallyCovered(_ rect: CGRect, by front: [CGRect]) -> Bool {
        var pieces = [rect]
        var covered = false
        for cover in front where cover.intersects(rect) {
            pieces = pieces.flatMap { piece -> [CGRect] in
                let hit = piece.intersection(cover)
                guard !hit.isEmpty else { return [piece] }
                covered = true
                return [
                    CGRect(x: piece.minX, y: piece.minY, width: piece.width, height: hit.minY - piece.minY),
                    CGRect(x: piece.minX, y: hit.maxY, width: piece.width, height: piece.maxY - hit.maxY),
                    CGRect(x: piece.minX, y: hit.minY, width: hit.minX - piece.minX, height: hit.height),
                    CGRect(x: hit.maxX, y: hit.minY, width: piece.maxX - hit.maxX, height: hit.height),
                ].filter { !$0.isEmpty }
            }
            if pieces.isEmpty { return false }
        }
        return covered
    }

    static func capture(_ windows: [WindowDetector.WindowInfo]) -> AsyncStream<Self> {
        let screens = NSScreen.screens
        var front: [CGRect] = []
        var targets: [(WindowDetector.WindowInfo, Int, Int)] = []
        let pointer = NSEvent.mouseLocation
        var candidates: [(WindowDetector.WindowInfo, CGFloat)] = []
        for window in windows {
            defer { front.append(window.bounds) }
            guard window.layer == 0, window.id != 0 else { continue }
            let displays = screens.filter { $0.frame.intersects(window.bounds) }
            guard displays.contains(where: { partiallyCovered($0.frame.intersection(window.bounds), by: front) }),
                let scale = displays.map(\.backingScaleFactor).max()
            else { continue }
            candidates.append((window, scale))
        }
        for (window, scale) in candidates.sorted(by: { $0.0.bounds.contains(pointer) && !$1.0.bounds.contains(pointer) }
        ) {
            let width = Int((window.bounds.width * scale).rounded())
            let height = Int((window.bounds.height * scale).rounded())
            guard width > 0, height > 0, width <= 16384, height <= 16384 else { continue }
            targets.append((window, width, height))
            if targets.count == 6 { break }
        }
        let (stream, output) = AsyncStream<Self>.makeStream()
        guard !targets.isEmpty else { output.finish(); return stream }
        let primaryHeight = screens.first?.frame.height ?? 0
        let task = Task {
            defer { output.finish() }
            guard let content = try? await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: true),
                !Task.isCancelled
            else { return }
            await withTaskGroup(of: Void.self) { group in
                for (info, width, height) in targets {
                    guard let window = content.windows.first(where: { $0.windowID == info.id }),
                        window.owningApplication?.processID == info.ownerPID,
                        window.frame.flippedVertically(within: primaryHeight) == info.bounds
                    else { continue }
                    let filter = SCContentFilter(desktopIndependentWindow: window)
                    let frame = info.bounds
                    group.addTask {
                        guard !Task.isCancelled else { return }
                        let config = SCStreamConfiguration()
                        config.width = width
                        config.height = height
                        config.showsCursor = false
                        config.ignoreShadowsSingleWindow = true
                        config.ignoreGlobalClipSingleWindow = true
                        config.includeChildWindows = false
                        guard
                            let image = try? await SCScreenshotManager.captureImage(
                                contentFilter: filter, configuration: config),
                            image.width == width, image.height == height, !Task.isCancelled
                        else { return }
                        output.yield(Self(frame: frame, image: image))
                    }
                }
            }
        }
        output.onTermination = { _ in task.cancel() }
        return stream
    }
}
