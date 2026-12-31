import AppKit
import Carbon.HIToolbox
import XCTest
@testable import SniprKit

@MainActor
final class WindowDetectorTests: XCTestCase {
    /// Real-world window list captured on a two-display setup (CG coordinates), front to back.
    func testKeepsWhatCanBePointedAtAndSkipsScreenOverlays() {
        typealias W = WindowDetector.WindowInfo
        let cursor = Int(CGWindowLevelForKey(.cursorWindow))
        let windows = [
            W(layer: cursor, alpha: 1, bounds: CGRect(x: 600, y: 400, width: 32, height: 32)),  // the pointer
            W(layer: 102, alpha: 1, bounds: CGRect(x: 1792, y: 0, width: 128, height: 5)),  // Hammerspoon edge strip
            W(layer: 25, alpha: 1, bounds: CGRect(x: 0, y: 0, width: 1920, height: 1080)),  // scrolling capture dimming
            W(layer: 24, alpha: 1, bounds: CGRect(x: 0, y: 0, width: 1920, height: 1080)),  // Screenshot app overlay
            W(layer: 24, alpha: 1, bounds: CGRect(x: 0, y: 0, width: 1920, height: 30)),  // menu bar
            W(layer: 20, alpha: 1, bounds: CGRect(x: 0, y: 0, width: 1920, height: 1080)),  // Dock overlay
            W(layer: 8, alpha: 1, bounds: CGRect(x: 1, y: 1078, width: 1, height: 1)),  // 1 × 1 tracker
            W(layer: 0, alpha: 0.005, bounds: CGRect(x: 300, y: 100, width: 800, height: 600)),  // invisible
            W(layer: 0, alpha: 0.011, bounds: CGRect(x: 358, y: 135, width: 1012, height: 734)),  // faint
            W(layer: 0, alpha: 1, bounds: CGRect(x: 174, y: 205, width: 1171, height: 762)),  // iTerm
            W(layer: 0, alpha: 1, bounds: CGRect(x: -1459, y: 51, width: 1440, height: 841)),  // VS Code
            W(layer: 0, alpha: 1, bounds: CGRect(x: 0, y: 0, width: 500, height: 500)),  // Snipr's Settings
            W(layer: -2_147_483_601, alpha: 1, bounds: CGRect(x: 8, y: 30, width: 180, height: 180)),  // desktop widget
        ]
        let screens = [CGRect(x: 0, y: 0, width: 1920, height: 1080), CGRect(x: -1470, y: 0, width: 1470, height: 956)]
        XCTAssertEqual(
            WindowDetector.filter(windows, screenBounds: screens).map(\.bounds),
            [
                CGRect(x: 0, y: 0, width: 1920, height: 30),
                CGRect(x: 358, y: 135, width: 1012, height: 734),
                CGRect(x: 174, y: 205, width: 1171, height: 762),
                CGRect(x: -1459, y: 51, width: 1440, height: 841),
                CGRect(x: 0, y: 0, width: 500, height: 500),
                CGRect(x: 8, y: 30, width: 180, height: 180),
            ])
    }

    func testAFullScreenAppWindowStaysInFrontOfTheWindowsItCovers() {
        typealias W = WindowDetector.WindowInfo
        let screen = CGRect(x: 0, y: 0, width: 1920, height: 1080)
        let behind = CGRect(x: 100, y: 100, width: 400, height: 300)
        let windows = [W(layer: 0, alpha: 1, bounds: screen), W(layer: 0, alpha: 1, bounds: behind)]
        XCTAssertEqual(WindowDetector.filter(windows, screenBounds: [screen]).map(\.bounds), [screen, behind])
    }
}
