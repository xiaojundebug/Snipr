import AppKit
import SniprCore
import UniformTypeIdentifiers

/// Writes captures as PNG files: to the save folder, or wherever the user picks if they prefer to be asked.
enum ImageSaver {
    /// Writes to the save folder, or asks where if the user prefers that. Call it once any capture overlay
    /// is gone, since it may show a save panel.
    @discardableResult
    static func save(_ image: CapturedImage, preferences: Preferences) -> Bool {
        let url =
            preferences.askWhereToSave
            ? askForLocation(in: preferences.saveDirectory)
            : uniqueURL(in: preferences.saveDirectory, name: defaultFileName())
        do {
            return try write(image, to: url)
        } catch {
            Log.output.error("failed to save image (\(error.diagnosticCode, privacy: .public))")
            NSAlert.present(
                message: String(localized: "Couldn’t save the image"),
                suggestion: String(localized: "Check the save location and available disk space, then try again."))
            return false
        }
    }

    /// A cancelled panel supplies no URL. A failed write must leave an existing file intact.
    static func write(_ image: CapturedImage, to url: URL?) throws -> Bool {
        guard let url else { return false }
        let start = ContinuousClock.now
        guard let data = image.pngData else { throw CocoaError(.fileWriteUnknown) }
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: url, options: .atomic)
        Log.output.debug(
            "saved \(image.cgImage.width)×\(image.cgImage.height) image in \(start.elapsedMilliseconds) ms")
        return true
    }

    static func defaultFileName(date: Date = Date()) -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        return "Snipr-\(formatter.string(from: date)).png"
    }

    private static func askForLocation(in directory: URL) -> URL? {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.png]
        panel.directoryURL = directory
        panel.nameFieldStringValue = defaultFileName()
        panel.level = .modalPanel
        NSApp.activate(ignoringOtherApps: true)
        return panel.runModal() == .OK ? panel.url : nil
    }

    /// Avoids overwriting when two captures land in the same second.
    private static func uniqueURL(in directory: URL, name: String) -> URL {
        var url = directory.appendingPathComponent(name)
        let base = url.deletingPathExtension().lastPathComponent
        var n = 2
        while FileManager.default.fileExists(atPath: url.path) {
            url = directory.appendingPathComponent("\(base)-\(n).png")
            n += 1
        }
        return url
    }
}
