import CoreGraphics

/// One color per block, anchored in the original image's top-left pixel coordinates.
public struct PixelGrid {
    private let image: CGImage
    private let block: Int
    private let phase: CGPoint
    private let colors: CGImage

    public init?(image: CGImage, origin: CGPoint, block: Int) {
        // A block's channel sum must fit in UInt32.
        guard (2...4096).contains(block), let x = Int(exactly: origin.x), let y = Int(exactly: origin.y),
            x >= 0, y >= 0
        else { return nil }
        self.image = image
        self.block = block
        let phase = CGPoint(x: x % block, y: y % block)
        self.phase = phase
        let size = CGRect(x: 0, y: 0, width: image.width, height: image.height)
        guard
            let cells = Self.bitmap(
                image, width: (image.width + Int(phase.x) + block - 1) / block,
                height: (image.height + Int(phase.y) + block - 1) / block),
            Self.average(image, in: size, block: block, phase: phase, into: cells),
            let colors = cells.makeImage()
        else { return nil }
        self.colors = colors
    }

    /// The returned frame covers whole cells. Clip to the requested pixels when drawing it.
    public func sample(_ pixels: CGRect) -> (image: CGImage, frame: CGRect)? {
        let bounds = CGRect(x: 0, y: 0, width: image.width, height: image.height)
        guard !pixels.isEmpty, bounds.contains(pixels), pixels == pixels.integral else { return nil }
        let step = CGFloat(block)
        let start = pixels.offsetBy(dx: phase.x, dy: phase.y)
        let x = floor(start.minX / step), y = floor(start.minY / step)
        let cells = CGRect(x: x, y: y, width: ceil(start.maxX / step) - x, height: ceil(start.maxY / step) - y)
        let frame = CGRect(
            x: cells.minX * step - phase.x, y: cells.minY * step - phase.y,
            width: cells.width * step, height: cells.height * step)
        if pixels == bounds { return (colors, frame) }
        guard let cached = colors.cropping(to: cells) else { return nil }
        if frame.intersection(bounds) == pixels { return (cached, frame) }

        guard let result = Self.bitmap(image, width: cached.width, height: cached.height) else { return nil }
        result.draw(cached, in: CGRect(origin: .zero, size: cells.size))

        // Peel off truncated cells once, including corners and selections narrower than one block.
        var remaining = pixels
        let cuts: [(CGRectEdge, CGFloat)] = [
            (.minXEdge, pixels.minX - frame.minX), (.maxXEdge, frame.maxX - pixels.maxX),
            (.minYEdge, pixels.minY - frame.minY), (.maxYEdge, frame.maxY - pixels.maxY),
        ]
        for (side, cut) in cuts where cut > 0 {
            if remaining.isEmpty { break }
            let (edge, rest) = remaining.divided(atDistance: step - cut, from: side)
            remaining = rest
            let offset = CGPoint(x: edge.minX - frame.minX, y: edge.minY - frame.minY)
            guard Self.average(image, in: edge, block: block, phase: offset, into: result) else { return nil }
        }
        guard let sampled = result.makeImage() else { return nil }
        return (sampled, frame)
    }

    private static func bitmap(_ image: CGImage, width: Int, height: Int) -> CGContext? {
        CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
            space: image.colorSpace ?? CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
    }

    /// Average exact pixel intervals. Interpolated downsampling can blend neighboring cells.
    private static func average(
        _ image: CGImage, in rect: CGRect, block: Int, phase: CGPoint, into output: CGContext
    ) -> Bool {
        guard let crop = image.cropping(to: rect),
            let bitmap = bitmap(image, width: crop.width, height: crop.height),
            let src = bitmap.data, let dst = output.data
        else { return false }
        defer { withExtendedLifetime((bitmap, output)) {} }
        bitmap.draw(crop, in: CGRect(origin: .zero, size: rect.size))
        let dx = Int(phase.x), dy = Int(phase.y)
        var y = 0
        while y < crop.height {
            let row = (y + dy) / block
            let endY = min(crop.height, (row + 1) * block - dy)
            var x = 0
            while x < crop.width {
                let column = (x + dx) / block
                let endX = min(crop.width, (column + 1) * block - dx)
                var sum = SIMD4<UInt32>.zero
                for j in y..<endY {
                    let line = (src + j * bitmap.bytesPerRow).assumingMemoryBound(to: SIMD4<UInt8>.self)
                    for i in x..<endX { sum &+= SIMD4<UInt32>(truncatingIfNeeded: line[i]) }
                }
                let count = UInt32((endX - x) * (endY - y))
                // A one-pixel corner would otherwise reproduce the original pixel.
                let color: SIMD4<UInt8> = count == 1 ? [0, 0, 0, 255] : SIMD4(truncatingIfNeeded: sum / count)
                dst.storeBytes(of: color, toByteOffset: row * output.bytesPerRow + column * 4, as: SIMD4<UInt8>.self)
                x = endX
            }
            y = endY
        }
        return true
    }
}
