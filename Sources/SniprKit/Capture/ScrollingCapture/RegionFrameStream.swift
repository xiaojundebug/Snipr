import AppKit
import CoreImage
import ScreenCaptureKit

/// Streams frames of a screen region (excluding Snipr's own windows) while the user scrolls.
final class RegionFrameStream {
    nonisolated struct Frame: Sendable {
        let image: CGImage
        let queuedAt = ContinuousClock.now
    }

    /// The frames in capture order. It finishes when the stream stops and throws if capture fails.
    let frames: AsyncThrowingStream<Frame, Error>
    private let receiver: FrameReceiver
    private var stream: SCStream?

    struct DisplayNotFound: LocalizedError {
        var errorDescription: String? { String(localized: "The selected display is unavailable.") }
    }

    init() {
        let (frames, continuation) = AsyncThrowingStream.makeStream(of: Frame.self)
        self.frames = frames
        receiver = FrameReceiver(continuation: continuation)
    }

    /// Smaller viewports lose overlap sooner at the same scrolling speed in points per second.
    static func frameRate(forHeight height: CGFloat) -> Int32 {
        switch height {
        case ...400: 60
        case ...800: 30
        default: 20
        }
    }

    func start(in region: ScreenRegion) async throws {
        try Task.checkCancellation()
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        try Task.checkCancellation()
        guard let id = region.screen.displayID,
            let display = content.displays.first(where: { $0.displayID == id })
        else { throw DisplayNotFound() }
        let snipr = content.applications.filter { $0.processID == ProcessInfo.processInfo.processIdentifier }
        let filter = SCContentFilter(display: display, excludingApplications: snipr, exceptingWindows: [])

        let config = SCStreamConfiguration()
        config.sourceRect = region.sourceRect
        config.width = Int((region.frame.width * region.scale).rounded())
        config.height = Int((region.frame.height * region.scale).rounded())
        config.minimumFrameInterval = CMTime(value: 1, timescale: Self.frameRate(forHeight: region.frame.height))
        config.pixelFormat = kCVPixelFormatType_32BGRA
        config.showsCursor = false
        config.queueDepth = 5

        let stream = SCStream(filter: filter, configuration: config, delegate: receiver)
        try stream.addStreamOutput(receiver, type: .screen, sampleHandlerQueue: receiver.queue)
        try await stream.startCapture()
        // stop() may have run while ScreenCaptureKit was starting, before we owned the stream.
        self.stream = stream
        if Task.isCancelled { stop() }
    }

    /// Stops accepting frames. The consumer can still drain frames already in the buffer.
    func stop() {
        stream?.stopCapture { error in
            if let error {
                Log.capture.warning("failed to stop capture stream (\(error.diagnosticCode, privacy: .public))")
            }
        }
        stream = nil
        receiver.finish()
    }
}

/// Takes ScreenCaptureKit's callbacks on its own queue and passes the frames on. It holds only Sendable
/// state, so the compiler can vouch for the thread hop.
private nonisolated final class FrameReceiver: NSObject, SCStreamOutput, SCStreamDelegate, Sendable {
    typealias Frame = RegionFrameStream.Frame
    let queue = DispatchQueue(label: "snipr.scroll.frames")
    private let continuation: AsyncThrowingStream<Frame, Error>.Continuation
    private let context = CIContext()

    init(continuation: AsyncThrowingStream<Frame, Error>.Continuation) {
        self.continuation = continuation
    }

    func finish() {
        continuation.finish()
    }

    func stream(_ stream: SCStream, didOutputSampleBuffer buffer: CMSampleBuffer, of type: SCStreamOutputType) {
        guard type == .screen, buffer.isValid,
            let info = CMSampleBufferGetSampleAttachmentsArray(buffer, createIfNecessary: false)
                as? [[SCStreamFrameInfo: Any]],
            let raw = info.first?[.status] as? Int, SCFrameStatus(rawValue: raw) == .complete,
            let pixels = buffer.imageBuffer
        else { return }
        let image = CIImage(cvPixelBuffer: pixels)
        guard let frame = context.createCGImage(image, from: image.extent) else { return }
        continuation.yield(Frame(image: frame))
    }

    func stream(_ stream: SCStream, didStopWithError error: Error) {
        continuation.finish(throwing: error)
    }
}
