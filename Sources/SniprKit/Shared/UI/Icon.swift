import AppKit

/// Snipr's icons as template images, tinted by the control that shows them.
enum Icon {
    private static var cache: [String: NSImage] = [:]

    static func image(_ name: IconName, size: CGFloat = 18) -> NSImage {
        let key = "\(name.rawValue)@\(size)"
        if let cached = cache[key] { return cached }
        guard let image = NSImage(data: Data(name.svg.utf8)) else {
            assertionFailure("Icon \(name) is not valid SVG")
            return NSImage()
        }
        image.size = NSSize(width: size, height: size)
        image.isTemplate = true
        cache[key] = image
        return image
    }
}
