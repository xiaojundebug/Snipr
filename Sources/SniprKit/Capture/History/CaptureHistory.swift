import AppKit
import ImageIO
import Observation
import SniprCore
import UniformTypeIdentifiers

/// Each revision has an immutable folder. An atomic index write commits the change to disk.
@Observable
final class CaptureHistory {
    nonisolated struct Entry: Identifiable, Equatable, Codable, Sendable {
        let id: UUID
        let date: Date
        let scale: CGFloat
        let gridOrigin: CGPoint?
    }

    private(set) var listed: [Entry] = []
    @ObservationIgnored private var thumbnails: [UUID: NSImage] = [:]
    @ObservationIgnored private let directory: URL
    @ObservationIgnored private let preferences: Preferences
    @ObservationIgnored private var generation = 0
    private static let disk = DispatchQueue(label: "snipr.history")

    static let defaultDirectory = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("Snipr/History", isDirectory: true)

    init(directory: URL = defaultDirectory, preferences: Preferences) {
        self.directory = directory
        self.preferences = preferences
        do {
            listed = try Self.disk.sync { try Self.readIndex(in: directory) ?? [] }
            trim()
            scheduleCleanup()
        } catch {
            Log.history.error("failed to load history (\(error.diagnosticCode, privacy: .public))")
        }
        trimWhenTheLimitChanges()
    }

    /// Wait for all pending changes, including file deletion, before exiting.
    static func flush() async {
        await withCheckedContinuation { done in
            disk.async { DispatchQueue.main.async { done.resume() } }
        }
    }

    /// When history is enabled, a stale editor or pin adds a new entry rather than replacing a newer edit.
    @discardableResult
    func record(_ capture: FinishedCapture, replacing id: UUID? = nil) -> UUID? {
        let limit = preferences.historyLimit
        guard limit > 0 else { return nil }
        let entry = Entry(id: UUID(), date: Date(), scale: capture.source.scale, gridOrigin: capture.gridOrigin)
        update(writing: (entry, capture)) { previous in
            [entry] + previous.filter { $0.id != id }.prefix(limit - 1)
        }
        return entry.id
    }

    func delete(_ entry: Entry) {
        update { $0.filter { $0.id != entry.id } }
    }

    func clear() {
        scheduleCleanup()
        update { _ in [] }
    }

    private func trim() {
        let limit = preferences.historyLimit
        guard listed.count > limit else { return }
        update { Array($0.prefix(limit)) }
    }

    private func trimWhenTheLimitChanges() {
        withObservationTracking {
            _ = preferences.historyLimit
        } onChange: { [weak self] in
            DispatchQueue.main.async {
                self?.trim()
                self?.trimWhenTheLimitChanges()
            }
        }
    }

    /// Show changes immediately, but apply each to the last successful index on disk. A failed
    /// write must not leak into a later index, even when several captures are queued together.
    private func update(
        writing snapshot: (Entry, FinishedCapture)? = nil,
        _ change: @escaping @Sendable ([Entry]) -> [Entry]
    ) {
        let before = listed
        listed = change(before)
        let visible = Set(listed.map(\.id))
        thumbnails = thumbnails.filter { visible.contains($0.key) }
        generation += 1
        Self.disk.async { [weak self, directory, generation] in
            var committed = before
            do {
                committed = try Self.readIndex(in: directory, recover: snapshot != nil) ?? []
                let next = change(committed)
                if let (entry, capture) = snapshot {
                    try Self.write(capture, to: directory.appendingPathComponent(entry.id.uuidString))
                }
                if next != committed {
                    try JSONEncoder().encode(next).write(
                        to: directory.appendingPathComponent("index.json"), options: .atomic)
                }
                let kept = Set(next.map(\.id))
                for old in committed where !kept.contains(old.id) { Self.remove(old, in: directory) }
                committed = next
            } catch {
                if let (entry, _) = snapshot { Self.remove(entry, in: directory) }
                Log.history.error("failed to update history (\(error.diagnosticCode, privacy: .public))")
            }
            DispatchQueue.main.async { [weak self, committed] in
                guard let self, self.generation == generation, self.listed != committed else { return }
                self.listed = committed
            }
        }
    }

    /// A missing index is not proof that the history is empty.
    private nonisolated static func readIndex(in directory: URL, recover: Bool = false) throws -> [Entry]? {
        let url = directory.appendingPathComponent("index.json")
        do {
            let data = try Data(contentsOf: url)
            let entries = try JSONDecoder().decode([Entry].self, from: data)
            guard entries.allSatisfy({ $0.scale > 0 }), Set(entries.map(\.id)).count == entries.count else {
                throw CocoaError(.fileReadCorruptFile)
            }
            return entries
        } catch CocoaError.fileReadNoSuchFile {
            // If a new capture rebuilds a missing index, protect the older snapshots on later launches too.
            if recover, FileManager.default.fileExists(atPath: directory.path),
                try FileManager.default.contentsOfDirectory(atPath: directory.path).contains(where: {
                    UUID(uuidString: $0) != nil
                })
            {
                Log.history.error("failed to locate history index for existing snapshots")
                try Data("Missing index.json".utf8).write(
                    to: directory.appendingPathComponent("index-missing.damaged"), options: .atomic)
            }
            return nil
        } catch {
            // Preserve a corrupt index before starting a new history. Never treat an I/O error as empty.
            guard recover, error is DecodingError || (error as? CocoaError)?.code == .fileReadCorruptFile else {
                throw error
            }
            try FileManager.default.copyItem(at: url, to: directory.appendingPathComponent("index-\(UUID()).damaged"))
            return []
        }
    }

    /// A crash can leave a new folder just before publishing the index, or an old one just after.
    /// Scan only at launch and on Clear, serialized with writes. Never guess during index recovery.
    private func scheduleCleanup() {
        Self.disk.async { [directory] in
            let manager = FileManager.default
            let index = directory.appendingPathComponent("index.json")
            do {
                guard Self.isRegularFile(index),
                    try directory.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink == false,
                    let entries = try Self.readIndex(in: directory)
                else { return }
                let kept = Set(entries.map(\.id))
                let names = try manager.contentsOfDirectory(atPath: directory.path)
                guard !names.contains(where: { $0.hasPrefix("index-") && $0.hasSuffix(".damaged") }) else { return }
                for name in names {
                    guard let id = UUID(uuidString: name), !kept.contains(id) else { continue }
                    let folder = directory.appendingPathComponent(name)
                    guard Self.isSnapshotFolder(folder) else { continue }
                    try manager.removeItem(at: folder)
                }
            } catch {
                Log.history.warning("failed to clean up history (\(error.diagnosticCode, privacy: .public))")
            }
        }
    }

    /// Keep unknown files, nested directories and links. The source is written last.
    private nonisolated static func isSnapshotFolder(_ folder: URL) -> Bool {
        guard let values = try? folder.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey]),
            values.isDirectory == true, values.isSymbolicLink == false,
            let files = try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
        else { return false }
        let names = Set(files.map(\.lastPathComponent))
        guard
            names == ["thumbnail.png", "annotations.json", "source.png"]
                || names == ["thumbnail.png", "annotations.json"]
        else { return false }
        return files.allSatisfy { isRegularFile($0) }
    }

    private nonisolated static func isRegularFile(_ url: URL) -> Bool {
        let values = try? url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey])
        return values?.isRegularFile == true && values?.isSymbolicLink == false
    }

    private nonisolated static func write(_ capture: FinishedCapture, to folder: URL) throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        guard let thumbnail = thumbnail(of: capture.image.cgImage), let preview = png(thumbnail),
            let source = png(capture.source.cgImage)
        else { throw CocoaError(.fileWriteUnknown) }
        try preview.write(to: folder.appendingPathComponent("thumbnail.png"))
        try JSONEncoder().encode(capture.annotations).write(to: folder.appendingPathComponent("annotations.json"))
        try source.write(to: folder.appendingPathComponent("source.png"))
    }

    private nonisolated static func remove(_ entry: Entry, in directory: URL) {
        do {
            try FileManager.default.removeItem(at: directory.appendingPathComponent(entry.id.uuidString))
        } catch CocoaError.fileNoSuchFile {
            return
        } catch {
            Log.history.error("failed to remove history snapshot (\(error.diagnosticCode, privacy: .public))")
        }
    }

    /// Queue behind pending writes without blocking the UI. Don't deliver a revision that was
    /// deleted, replaced or rolled back while its files were loading.
    private func read<Value: Sendable>(
        _ id: UUID, _ load: @escaping @Sendable (URL) throws -> Value
    ) async throws -> Value? {
        guard !Task.isCancelled, listed.contains(where: { $0.id == id }) else { return nil }
        let folder = directory.appendingPathComponent(id.uuidString)
        let result: Result<Value, Error> = await withCheckedContinuation { done in
            Self.disk.async { done.resume(returning: Result { try load(folder) }) }
        }
        guard !Task.isCancelled, listed.contains(where: { $0.id == id }) else { return nil }
        return try result.get()
    }

    func capture(_ id: UUID) async throws -> FinishedCapture? {
        guard let entry = listed.first(where: { $0.id == id }) else { return nil }
        let snapshot: (CGImage, [Annotation])? = try await read(id) { folder in
            let image = try Self.image(at: folder.appendingPathComponent("source.png"))
            let data = try Data(contentsOf: folder.appendingPathComponent("annotations.json"))
            return (image, try JSONDecoder().decode([Annotation].self, from: data))
        }
        guard let (image, annotations) = snapshot else { return nil }
        let source = CapturedImage(cgImage: image, scale: entry.scale)
        guard
            let capture = FinishedCapture(
                source: source, annotations: annotations, gridOrigin: entry.gridOrigin ?? .zero)
        else {
            throw CocoaError(.fileReadUnknown)
        }
        return capture
    }

    func thumbnail(_ entry: Entry) async -> NSImage? {
        if let cached = thumbnails[entry.id] { return cached }
        do {
            let image = try await read(entry.id) { try Self.image(at: $0.appendingPathComponent("thumbnail.png")) }
            guard let image else { return nil }
            let thumbnail = NSImage(cgImage: image, size: .zero)
            thumbnails[entry.id] = thumbnail
            return thumbnail
        } catch {
            Log.history.error("failed to read history thumbnail (\(error.diagnosticCode, privacy: .public))")
            return nil
        }
    }

    /// The whole of `image`, scaled down to fit 360 pixels.
    private nonisolated static func thumbnail(of image: CGImage) -> CGImage? {
        let k = min(1, 360 / CGFloat(max(image.width, image.height)))
        let width = max(1, Int((CGFloat(image.width) * k).rounded()))
        let height = max(1, Int((CGFloat(image.height) * k).rounded()))
        guard
            let ctx = CGContext(
                data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                space: image.colorSpace ?? CGColorSpace(name: CGColorSpace.sRGB)!,
                bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)
        else { return nil }
        ctx.interpolationQuality = .high
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        return ctx.makeImage()
    }

    private nonisolated static func png(_ image: CGImage) -> Data? {
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil)
        else { return nil }
        CGImageDestinationAddImage(destination, image, nil)
        return CGImageDestinationFinalize(destination) ? data as Data : nil
    }

    private nonisolated static func image(at url: URL) throws -> CGImage {
        // Decode here, not lazily on the first draw on the main thread.
        let options = [kCGImageSourceShouldCacheImmediately: true] as CFDictionary
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
            let image = CGImageSourceCreateImageAtIndex(source, 0, options)
        else { throw CocoaError(.fileReadCorruptFile) }
        return image
    }
}
