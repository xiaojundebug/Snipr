import CoreGraphics
import SniprCore
import XCTest

final class PixelColorTests: XCTestCase {
    /// 4 × 2 pixels: top row red, bottom row blue.
    private func makeImage() -> CGImage {
        let ctx = CGContext(
            data: nil, width: 4, height: 2, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.setFillColor(CGColor(srgbRed: 0, green: 0, blue: 1, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: 4, height: 1))  // Quartz y = 0 is the bottom row
        ctx.setFillColor(CGColor(srgbRed: 1, green: 0, blue: 0, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 1, width: 4, height: 1))
        return ctx.makeImage()!
    }

    func testSamplingUsesATopLeftOrigin() {
        let image = makeImage()
        XCTAssertEqual(PixelColor(in: image, x: 0, y: 0)?.formatted(.hex), "#FF0000")
        XCTAssertEqual(PixelColor(in: image, x: 3, y: 1)?.formatted(.rgb), "0, 0, 255")
        XCTAssertNil(PixelColor(in: image, x: 4, y: 0))
    }
}
