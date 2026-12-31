import AppKit
// ScreenCaptureKit's filters and displays are immutable descriptions, not yet marked Sendable.
@preconcurrency import ScreenCaptureKit

/// Captures every display concurrently at native pixel resolution. The displays are kept between
/// captures and refetched when the screen layout changes, so a capture doesn't repeat the lookup.
@MainActor
enum ScreenCapturer {
    private static var displays: [CGDirectDisplayID: SCDisplay] = [:]
    private static var watchesDisplays = false

    static func captureAll() async throws -> [ScreenSnapshot] {
        watchDisplaysIfNeeded()
        do {
            let start = ContinuousClock.now
            let snapshots = try await capture()
            if !snapshots.isEmpty {
                Log.capture.debug("screen capture: \(start.elapsedMilliseconds) ms, displays: \(snapshots.count)")
            }
            return snapshots
        } catch {
            displays.removeAll()  // a stale catalog is the likely cause; refetch next time
            throw error
        }
    }

    /// Fills the catalog ahead of the first capture, which would otherwise wait for it.
    static func prewarm() async {
        _ = try? await catalog(for: NSScreen.screens)
    }

    private static func capture() async throws -> [ScreenSnapshot] {
        let screens = NSScreen.screens
        let displays = try await catalog(for: screens)
        let images = try await withThrowingTaskGroup(of: (Int, CGImage).self) { group in
            for (index, screen) in screens.enumerated() {
                guard let id = screen.displayID, let display = displays[id] else { continue }
                let filter = SCContentFilter(display: display, excludingWindows: [])
                let width = Int(screen.frame.width * screen.backingScaleFactor)
                let height = Int(screen.frame.height * screen.backingScaleFactor)
                group.addTask {
                    let config = SCStreamConfiguration()
                    config.width = width
                    config.height = height
                    config.showsCursor = false
                    config.captureResolution = .best
                    return (
                        index, try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
                    )
                }
            }
            var result: [(Int, CGImage)] = []
            for try await item in group { result.append(item) }
            return result
        }
        if !images.isEmpty, images.count < screens.count { Log.capture.error("failed to capture some displays") }
        return images.sorted { $0.0 < $1.0 }.map { ScreenSnapshot(screen: screens[$0.0], image: $0.1) }
    }

    /// The displays on screen, fetched when missing one of `screens` or when there's no catalog yet.
    private static func catalog(for screens: [NSScreen]) async throws -> [CGDirectDisplayID: SCDisplay] {
        let isMissing = screens.contains { $0.displayID.map { displays[$0] == nil } ?? false }
        if displays.isEmpty || isMissing {
            let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
            displays = Dictionary(content.displays.map { ($0.displayID, $0) }, uniquingKeysWith: { first, _ in first })
        }
        return displays
    }

    private static func watchDisplaysIfNeeded() {
        guard !watchesDisplays else { return }
        watchesDisplays = true
        NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main
        ) { _ in
            MainActor.assumeIsolated {
                displays.removeAll()
                Log.capture.info("display configuration changed; cleared display cache")
            }
        }
    }
}

/// A frozen image of one display at the moment of capture.
struct ScreenSnapshot {
    let screen: NSScreen
    let image: CGImage
    /// Screen frame in Cocoa global coordinates.
    var frame: CGRect { screen.frame }
    var scale: CGFloat { CGFloat(image.width) / screen.frame.width }
}
