import CoreGraphics

/// A screen pixel's color in the image's own color space (matches "Display native values" in Digital
/// Color Meter).
public struct PixelColor: Equatable, Sendable {
    public let red, green, blue: UInt8

    public enum Format: Sendable {
        case hex, rgb

        public mutating func toggle() { self = self == .hex ? .rgb : .hex }
    }

    public func formatted(_ format: Format) -> String {
        switch format {
        case .hex: String(format: "#%02X%02X%02X", red, green, blue)
        case .rgb: "\(red), \(green), \(blue)"
        }
    }
}

extension PixelColor {
    /// The color of the pixel at (x, y) in `image`, where (0, 0) is the top-left corner; nil outside it.
    public init?(in image: CGImage, x: Int, y: Int) {
        guard x >= 0, y >= 0, x < image.width, y < image.height,
            let pixel = image.cropping(to: CGRect(x: x, y: y, width: 1, height: 1))
        else { return nil }
        var space = image.colorSpace ?? CGColorSpace(name: CGColorSpace.sRGB)!
        if space.model != .rgb { space = CGColorSpace(name: CGColorSpace.sRGB)! }
        var data = [UInt8](repeating: 0, count: 4)
        let drawn: Bool = data.withUnsafeMutableBytes { buffer in
            guard
                let ctx = CGContext(
                    data: buffer.baseAddress, width: 1, height: 1, bitsPerComponent: 8,
                    bytesPerRow: 4, space: space,
                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
            else { return false }
            ctx.draw(pixel, in: CGRect(x: 0, y: 0, width: 1, height: 1))
            return true
        }
        guard drawn else { return nil }
        self.init(red: data[0], green: data[1], blue: data[2])
    }
}
