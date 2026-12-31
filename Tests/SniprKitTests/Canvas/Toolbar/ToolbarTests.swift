import AppKit
import XCTest
@testable import SniprKit

@MainActor
final class ToolbarTests: XCTestCase {
    func testZoomPercentageExpandsOnlyForLongTitlesAndReturnsToCompactSpacing() throws {
        _ = NSApplication.shared
        let zoom = ZoomControl()
        let label = try XCTUnwrap(zoom.subviews.compactMap { $0 as? NSButton }.first { $0.title == "100%" })
        let compact = label.frame
        XCTAssertEqual(compact.width, 40)
        for percent in [25, 400, 1250, 12500, 999999, 100] {
            zoom.setPercent(percent)
            XCTAssertEqual(label.frame.maxX, compact.maxX)
            XCTAssertGreaterThanOrEqual(label.frame.width, label.attributedTitle.size().width)
            XCTAssertTrue(zoom.subviews.allSatisfy { zoom.bounds.contains($0.frame) })
            if percent < 1000 { XCTAssertEqual(label.frame, compact) }
        }
    }

    func testEveryToolsOptionsFitTheWidestRow() {
        _ = NSApplication.shared
        let controls = ToolbarControls(
            preferences: ToolPreferences(store: MemoryStore()), offersCaptureActions: false)
        for tool in Tool.allCases {
            controls.setTool(tool)
            XCTAssertLessThanOrEqual(controls.optionsRow.frame.width, ToolOptionsRow.widestWidth, "\(tool)")
        }
    }
}
