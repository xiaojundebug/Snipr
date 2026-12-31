import CoreGraphics

/// A finished picture and the display scale it was captured at, so it can be shown, pasted and saved
/// at its on-screen size.
public struct CapturedImage: Sendable {
    public let cgImage: CGImage
    /// Pixels per point.
    public let scale: CGFloat

    public init(cgImage: CGImage, scale: CGFloat) {
        self.cgImage = cgImage
        self.scale = scale
    }

    public var pointSize: CGSize {
        CGSize(width: CGFloat(cgImage.width) / scale, height: CGFloat(cgImage.height) / scale)
    }
}
