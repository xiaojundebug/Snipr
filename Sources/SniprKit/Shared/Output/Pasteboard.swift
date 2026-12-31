import AppKit
import SniprCore

enum Pasteboard {
    private static var pending: Task<Void, Never>?

    /// History and direct OCR can finish out of order. A newer copy request, or a clipboard
    /// change in any app, takes precedence even if the old operation ignores cancellation.
    @discardableResult
    static func copyWhenReady<Value>(
        _ load: @escaping @MainActor () async throws -> Value, deliver: @escaping @MainActor (Value) -> Void,
        onFailure: @escaping @MainActor (Error) -> Void
    ) -> Task<Void, Never> {
        pending?.cancel()
        let changeCount = NSPasteboard.general.changeCount
        let task = Task {
            guard !Task.isCancelled else { return }
            do {
                let value = try await load()
                guard !Task.isCancelled, NSPasteboard.general.changeCount == changeCount else { return }
                deliver(value)
            } catch {
                guard !Task.isCancelled, NSPasteboard.general.changeCount == changeCount else { return }
                onFailure(error)
            }
        }
        pending = task
        return task
    }

    /// PNG for apps that keep transparency and color space, TIFF for older ones.
    @discardableResult
    static func copy(_ image: CapturedImage) -> Bool {
        let start = ContinuousClock.now
        let rep = image.bitmap
        let item = NSPasteboardItem()
        if let png = rep.representation(using: .png, properties: [:]) { item.setData(png, forType: .png) }
        if let tiff = rep.tiffRepresentation { item.setData(tiff, forType: .tiff) }
        if item.types.isEmpty {
            Log.output.error("failed to prepare image for clipboard")
        } else {
            if !item.types.contains(.png) { Log.output.warning("failed to prepare PNG; using TIFF") }
            if !item.types.contains(.tiff) { Log.output.warning("failed to prepare TIFF; using PNG") }
            let pasteboard = NSPasteboard.general
            pasteboard.clearContents()
            if pasteboard.writeObjects([item]) {
                Log.output.debug("copied \(rep.pixelsWide)×\(rep.pixelsHigh) image in \(start.elapsedMilliseconds) ms")
                return true
            }
            Log.output.error("failed to write image to clipboard")
        }
        NSAlert.present(
            message: String(localized: "Couldn’t copy to the clipboard"),
            suggestion: String(localized: "Try again or save it to a file."))
        return false
    }

    static func copy(_ text: String) {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        if !pasteboard.setString(text, forType: .string) {
            Log.output.error("failed to write string to clipboard")
            NSAlert.present(message: String(localized: "Couldn’t copy to the clipboard"))
        }
    }
}

extension CapturedImage {
    /// A bitmap whose point size makes Retina captures paste and open at their on-screen size (144 dpi).
    var bitmap: NSBitmapImageRep {
        let rep = NSBitmapImageRep(cgImage: cgImage)
        rep.size = pointSize
        return rep
    }

    var pngData: Data? {
        bitmap.representation(using: .png, properties: [:])
    }
}
