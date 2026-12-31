import AppKit
import SniprCore

/// Flattens a region of the source image and its annotations into the final picture.
enum ImageComposer {
    /// `region` is in source points; the result has the source's native pixel resolution.
    static func compose(
        source: SourceImage, region: CGRect, annotations: [Annotation], layout: AnnotationLayout
    ) -> CGImage? {
        guard let ctx = bitmap(source: source, region: region) else { return nil }
        AnnotationRenderer(source: source, region: region, layout: layout).draw(annotations, in: ctx)
        return ctx.makeImage()
    }

    /// An independent copy of the selected pixels, with its context in canvas points.
    static func bitmap(source: SourceImage, region: CGRect) -> CGContext? {
        let scale = source.scale
        let pixelRect = pixelRect(of: region, scale: scale)
        let width = Int(pixelRect.width), height = Int(pixelRect.height)
        guard width > 0, height > 0 else { return nil }

        let colorSpace = source.image.colorSpace ?? CGColorSpace(name: CGColorSpace.sRGB)!
        guard
            let ctx = CGContext(
                data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                space: colorSpace,
                bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue
                    | CGBitmapInfo.byteOrder32Little.rawValue)
        else { return nil }

        ctx.translateBy(x: -pixelRect.minX, y: -pixelRect.minY)
        ctx.scaleBy(x: scale, y: scale)
        ctx.interpolationQuality = .none
        ctx.draw(source.image, in: CGRect(origin: .zero, size: source.pointSize))
        ctx.interpolationQuality = .high
        return ctx
    }

    /// `region` (points) on the pixel grid (bottom-left origin).
    private static func pixelRect(of region: CGRect, scale: CGFloat) -> CGRect {
        let aligned = region.pixelAligned(scale: scale)
        return CGRect(
            x: aligned.minX * scale, y: aligned.minY * scale,
            width: aligned.width * scale, height: aligned.height * scale)
    }
}

/// A finished capture: the picture that leaves, and what it's made of, so it can be edited again.
struct FinishedCapture: Sendable {
    /// The picture with its annotations drawn in.
    let image: CapturedImage
    /// The picture without annotations.
    let source: CapturedImage
    let gridOrigin: CGPoint
    /// In `source` points.
    let annotations: [Annotation]

    init(_ image: CapturedImage) {
        self.image = image
        source = image
        gridOrigin = .zero
        annotations = []
    }

    init?(source: CapturedImage, annotations: [Annotation], gridOrigin: CGPoint) {
        let canvas = SourceImage(image: source.cgImage, pointSize: source.pointSize, gridOrigin: gridOrigin)
        self.init(canvas: canvas, region: CGRect(origin: .zero, size: source.pointSize), annotations: annotations)
    }

    /// Flatten from the same crop and local coordinates that will be saved for editing.
    init?(canvas: SourceImage, region: CGRect, annotations: [Annotation]) {
        let region = region.pixelAligned(scale: canvas.scale)
        guard !region.isEmpty, let crop = canvas.cropped(to: region) else { return nil }
        gridOrigin = crop.gridOrigin
        source = CapturedImage(cgImage: crop.image, scale: canvas.scale)
        let offset = CGPoint(x: -region.minX, y: -region.minY)
        self.annotations = offset == .zero ? annotations : annotations.map { $0.translated(by: offset) }
        if annotations.isEmpty {
            image = source
        } else {
            guard
                let composed = ImageComposer.compose(
                    source: crop, region: CGRect(origin: .zero, size: crop.pointSize), annotations: self.annotations,
                    layout: .standard)
            else { return nil }
            image = CapturedImage(cgImage: composed, scale: canvas.scale)
        }
    }
}
