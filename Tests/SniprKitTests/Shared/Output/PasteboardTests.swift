import AppKit
import XCTest
@testable import SniprKit

@MainActor
final class PasteboardTests: XCTestCase {
    func testOnlyCurrentCopyReportsLoadFailure() async {
        var failures = 0
        let first = Pasteboard.copyWhenReady { () async throws -> String in
            let newer = Pasteboard.copyWhenReady { () async throws -> String in
                throw CocoaError(.fileReadCorruptFile)
            } deliver: { _ in
                XCTFail("failed load delivered a value")
            } onFailure: { _ in
                failures += 1
            }
            await newer.value
            throw CocoaError(.fileReadUnknown)
        } deliver: { _ in
            XCTFail("superseded load delivered a value")
        } onFailure: { _ in
            XCTFail("superseded load reported an error")
        }
        await first.value
        XCTAssertEqual(failures, 1)
    }

    func testLateRecognitionCannotOverwriteANewerCopyEvenWhenItIgnoresCancellation() async {
        var delivered: [String] = []
        let first = Pasteboard.copyWhenReady {
            let newer = Pasteboard.copyWhenReady {
                "new"
            } deliver: {
                delivered.append($0)
            } onFailure: {
                XCTFail("unexpected failure: \($0)")
            }
            await newer.value
            return "old"
        } deliver: {
            delivered.append($0)
        } onFailure: {
            XCTFail("unexpected failure: \($0)")
        }
        await first.value
        XCTAssertEqual(delivered, ["new"])
    }
}
