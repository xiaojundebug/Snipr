import AppKit
import CoreGraphics
import CoreImage
import SniprCore

/// The image being annotated — a frozen screen or a finished capture — with its point geometry and
/// the pixelated and blurred copies mosaics draw from.
final class SourceImage {
    let image: CGImage
    /// Size of the canvas in points; `image` is drawn into `CGRect(origin: .zero, size: pointSize)`.
    let pointSize: CGSize
    /// Top-left pixel of this image in the original snapshot.
    let gridOrigin: CGPoint
    private var grids: [Int: PixelGrid] = [:]
    private var samples: [Int: (region: CGRect, result: Filtered)] = [:]
    typealias Filtered = (image: CGImage, frame: CGRect)
    private var crop: (region: CGRect, source: SourceImage)?
    private var reportedMosaicFailure = false
    private var blurs: [CGFloat: CGImage] = [:]

    init(image: CGImage, pointSize: CGSize, gridOrigin: CGPoint = .zero) {
        self.gridOrigin = gridOrigin
        self.image = image
        self.pointSize = pointSize
    }

    var scale: CGFloat { CGFloat(image.width) / pointSize.width }

    private func pixels(of region: CGRect) -> CGRect {
        CGRect(
            x: (region.minX * scale).rounded(), y: CGFloat(image.height) - (region.maxY * scale).rounded(),
            width: (region.width * scale).rounded(), height: (region.height * scale).rounded())
    }

    /// Mosaics and saved snapshots share this region-local bitmap. A pin must not retain the
    /// rest of the frozen screen through a CGImage subimage.
    func cropped(to region: CGRect) -> SourceImage? {
        if region == CGRect(origin: .zero, size: pointSize) { return self }
        if let crop, crop.region == region { return crop.source }
        guard let image = ImageComposer.bitmap(source: self, region: region)?.makeImage() else { return nil }
        let offset = pixels(of: region).origin
        let source = SourceImage(
            image: image, pointSize: region.size,
            gridOrigin: CGPoint(x: gridOrigin.x + offset.x, y: gridOrigin.y + offset.y))
        crop = (region, source)
        return source
    }

    func obscured(_ effect: Annotation.Mosaic.Effect, in region: CGRect) -> Filtered? {
        let result: Filtered?
        switch effect {
        case let .pixelate(block):
            result = Int(exactly: (block * scale).rounded()).flatMap { pixelated(block: max(2, $0), in: region) }
        case let .blur(radius):
            result = cropped(to: region)?.blurred(radius: radius).map { ($0, region) }
        }
        // Redraws retry the filter, but report the fallback only once per source.
        if result == nil, !reportedMosaicFailure {
            reportedMosaicFailure = true
            Log.capture.error("failed to render mosaic; using opaque black")
        }
        return result
    }

    private func pixelated(block: Int, in region: CGRect) -> Filtered? {
        if let cached = samples[block], cached.region == region { return cached.result }
        if grids[block] == nil { grids[block] = PixelGrid(image: image, origin: gridOrigin, block: block) }
        guard let (colors, frame) = grids[block]?.sample(pixels(of: region)) else { return nil }
        let rect = CGRect(
            x: frame.minX / scale, y: (CGFloat(image.height) - frame.maxY) / scale,
            width: frame.width / scale, height: frame.height / scale)
        samples[block] = (region, (colors, rect))
        return (colors, rect)
    }

    private func blurred(radius: CGFloat) -> CGImage? {
        if let cached = blurs[radius] { return cached }
        let result = MosaicFilter.blur(image, radius: radius * scale)
        blurs[radius] = result
        return result
    }
}

extension SourceImage {
    /// Pixel in `image` (top-left origin) under a view point (bottom-left origin).
    func pixelCoordinate(of p: CGPoint) -> (x: Int, y: Int) {
        CGRect(origin: .zero, size: pointSize).pixelIndex(at: p, scale: scale)
    }

    @discardableResult
    func copyColor(at point: CGPoint, format: PixelColor.Format) -> Bool {
        guard CGRect(origin: .zero, size: pointSize).contains(point), let color = color(at: pixelCoordinate(of: point))
        else {
            Log.capture.error("failed to sample cursor color")
            return false
        }
        Pasteboard.copy(color.formatted(format))
        return true
    }

    func color(at pixel: (x: Int, y: Int)) -> PixelColor? {
        PixelColor(in: image, x: pixel.x, y: pixel.y)
    }
}

/// Clamp before blurring to avoid transparent edges.
enum MosaicFilter {
    private static let context = CIContext(options: [.useSoftwareRenderer: false])

    /// A Gaussian blur `radius` pixels wide.
    static func blur(_ image: CGImage, radius: CGFloat) -> CGImage? {
        filter(image, "CIGaussianBlur", [kCIInputRadiusKey: radius])
    }

    private static func filter(_ image: CGImage, _ name: String, _ parameters: [String: Any]) -> CGImage? {
        let input = CIImage(cgImage: image)
        let extent = input.extent
        let output = input.clampedToExtent().applyingFilter(name, parameters: parameters).cropped(to: extent)
        return context.createCGImage(
            output, from: extent, format: .RGBA8,
            colorSpace: image.colorSpace ?? CGColorSpace(name: CGColorSpace.sRGB))
    }
}
