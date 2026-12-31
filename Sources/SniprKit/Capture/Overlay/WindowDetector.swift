import AppKit
import SniprCore

/// On-screen windows in front-to-back order, for selecting a window by pointing at it.
enum WindowDetector {
    struct WindowInfo {
        let layer: Int
        let alpha: Double
        var bounds: CGRect
        var ownerPID: pid_t = 0
        var id: CGWindowID = 0
    }

    /// Convert Quartz bounds to Cocoa global coordinates in front-to-back order.
    static func visibleWindows() -> [WindowInfo] {
        // Without the wallpaper and desktop icons: pointing at the desktop selects the screen. Desktop widgets stay.
        guard
            let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
                as? [[String: Any]]
        else {
            Log.capture.error("failed to read window list")
            return []
        }
        let infos: [WindowInfo] = list.compactMap { info in
            guard let boundsDict = info[kCGWindowBounds as String] as? NSDictionary,
                let bounds = CGRect(dictionaryRepresentation: boundsDict),
                let pid = info[kCGWindowOwnerPID as String] as? pid_t
            else { return nil }
            return WindowInfo(
                layer: info[kCGWindowLayer as String] as? Int ?? 0,
                alpha: info[kCGWindowAlpha as String] as? Double ?? 1,
                bounds: bounds, ownerPID: pid, id: info[kCGWindowNumber as String] as? CGWindowID ?? 0)
        }
        let primaryHeight = NSScreen.screens.first?.frame.height ?? 0
        let screens = NSScreen.screens.map {
            // Screen frames converted to CG coordinates for comparison with window bounds.
            CGRect(x: $0.frame.minX, y: primaryHeight - $0.frame.maxY, width: $0.frame.width, height: $0.frame.height)
        }
        return filter(infos, screenBounds: screens).map { info in
            var window = info
            window.bounds = info.bounds.flippedVertically(within: primaryHeight)
            return window
        }
    }

    /// Keeps the windows the user can see and point at, Snipr's own included, front to back.
    static func filter(_ windows: [WindowInfo], screenBounds: [CGRect]) -> [WindowInfo] {
        let cursorLayer = Int(CGWindowLevelForKey(.cursorWindow))
        return windows.filter { w in
            w.alpha >= 0.01  // invisible windows
                && w.layer < cursorLayer  // the pointer
                && min(w.bounds.width, w.bounds.height) >= 10  // edge-trigger strips, 1 × 1 trackers
                // Overlays above normal windows that cover a screen: the Dock's, the Screenshot app's,
                // a scrolling capture's dimming.
                && !(w.layer > 0 && screenBounds.contains { coversMostOf($0, by: w.bounds) })
        }
    }

    private static func coversMostOf(_ screen: CGRect, by rect: CGRect) -> Bool {
        let i = screen.intersection(rect)
        guard !i.isNull else { return false }
        return i.width * i.height >= screen.width * screen.height * 0.9
    }
}
