import AppKit
import SniprCore
import SwiftUI
import VisionKit

/// Captured text: the image with its text highlighted beside the text to edit, copy, or read again in
/// another language. ⌘↩ copies and closes; Esc closes.
final class TextResultWindow: NSObject, NSWindowDelegate, ImageAnalysisOverlayViewDelegate {
    var onClose: (() -> Void)?

    private var window: ResultWindow!
    private let result: RecognizedText
    private let overlay = ImageAnalysisOverlayView()

    init(image: CapturedImage, language: String?, copy: @escaping (String) -> Void) {
        result = RecognizedText(image: image.cgImage, language: language)
        super.init()

        let imageView = NSImageView(image: NSImage(cgImage: image.cgImage, size: image.pointSize))
        imageView.frame = CGRect(origin: .zero, size: image.pointSize)
        imageView.imageScaling = .scaleAxesIndependently
        overlay.frame = imageView.bounds
        overlay.autoresizingMask = [.width, .height]
        overlay.trackingImageView = imageView
        overlay.preferredInteractionTypes = .automaticTextOnly
        // No translate or link buttons over the text.
        overlay.isSupplementaryInterfaceHidden = true
        overlay.delegate = self
        imageView.addSubview(overlay)
        let zooming = ZoomingScrollView(document: imageView)
        zooming.prefersFit = true
        let zoom = ZoomControl(offersFitWidth: false)
        zooming.connect(zoom)

        result.onRecognized = { [overlay] analysis in
            overlay.analysis = analysis
            overlay.selectableItemsHighlighted = true
        }
        let view = TextResultView(result: result, image: zooming, zoom: zoom) { [weak self] in
            guard let self else { return }
            close()
            copy(result.text)
        }
        window = ResultWindow(
            rootView: view, title: String(localized: "Extracted Text"), defaultSize: NSSize(width: 900, height: 520),
            style: [.resizable], autosaveName: "CapturedText")
        window.zoomingView = zooming
        window.delegate = self
    }

    func show() {
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
        result.recognize()
    }

    func close() {
        window.close()
    }

    func windowWillClose(_ notification: Notification) {
        result.cancel()
        onClose?()
    }

    func textSelectionDidChange(_ overlayView: ImageAnalysisOverlayView) {
        guard let range = overlayView.selectedRanges.first else { return }
        result.select(range, in: overlayView.text)
    }
}

/// The text read from an image in a language, read again whenever the language changes.
@Observable
private final class RecognizedText {
    var text = ""
    var selection: TextSelection?
    var language: String? {
        didSet { if language != oldValue { recognize() } }
    }
    private(set) var isRecognizing = false
    private(set) var error: String?
    /// Called with what each reading found and where; nil if it failed.
    @ObservationIgnored var onRecognized: ((ImageAnalysis?) -> Void)?

    @ObservationIgnored private let image: CGImage
    @ObservationIgnored private var task: Task<Void, Never>?

    init(image: CGImage, language: String?) {
        self.image = image
        self.language = language
    }

    func recognize() {
        task?.cancel()
        isRecognizing = true
        error = nil
        task = Task { [image, language] in
            do {
                let analysis = try await TextRecognizer.analysis(of: image, language: language)
                guard !Task.isCancelled else { return }
                text = analysis.transcript
                onRecognized?(analysis)
            } catch {
                guard !Task.isCancelled else { return }
                text = ""
                Log.capture.error("failed to recognize text (\(error.diagnosticCode, privacy: .public))")
                self.error = String(localized: "Couldn’t recognize text")
                onRecognized?(nil)
            }
            isRecognizing = false
        }
    }

    func cancel() {
        task?.cancel()
    }

    /// Mirrors a selection made in the image, while the text is unedited.
    func select(_ range: Range<String.Index>, in imageText: String) {
        guard text == imageText else { return }
        let lower = text.index(
            text.startIndex, offsetBy: imageText.distance(from: imageText.startIndex, to: range.lowerBound))
        let upper = text.index(lower, offsetBy: imageText.distance(from: range.lowerBound, to: range.upperBound))
        selection = TextSelection(range: lower..<upper)
    }
}

private struct TextResultView: View {
    @Bindable var result: RecognizedText
    let image: NSView
    let zoom: ZoomControl
    let copy: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            HSplitView {
                Hosted(view: image)
                    .frame(minWidth: 240, maxWidth: .infinity, maxHeight: .infinity)
                ZStack {
                    TextEditor(text: $result.text, selection: $result.selection)
                        .font(.system(size: 13))
                        .scrollContentBackground(.hidden)
                        .padding(8)
                        .opacity(result.isRecognizing ? 0.4 : 1)
                    if result.isRecognizing {
                        ProgressView().controlSize(.small)
                    } else if let error = result.error {
                        Text(error).foregroundStyle(.red).padding()
                    } else if result.text.isEmpty {
                        Text("No text found").foregroundStyle(.secondary)
                    }
                }
                .frame(minWidth: 220, maxWidth: .infinity, maxHeight: .infinity)
            }
            Divider()
            HStack {
                Hosted(view: zoom)
                    .fixedSize()
                Spacer()
                RecognitionLanguagePicker(title: String(localized: "Language"), language: $result.language)
                    .fixedSize()
                Button("Copy", action: copy)
                    .keyboardShortcut(.return, modifiers: .command)
                    .buttonStyle(.borderedProminent)
                    .disabled(result.isRecognizing || result.text.isEmpty)
            }
            // Less the zoom buttons' 7 pt transparent margins: 12 pt to the edges throughout.
            .padding(.leading, 5)
            .padding(.trailing, 12)
            .padding(.vertical, 7)
        }
        .frame(minWidth: 640, minHeight: 320)
    }
}

/// An AppKit view the window made, shown in SwiftUI.
private struct Hosted: NSViewRepresentable {
    let view: NSView

    func makeNSView(context: Context) -> NSView { view }
    func updateNSView(_ nsView: NSView, context: Context) {}
}

/// Also handles ⌘C, zooming and Esc.
private final class ResultWindow: StandardWindow {
    weak var zoomingView: ZoomingScrollView?

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if zoomingView?.handleZoomKey(event) == true || super.performKeyEquivalent(with: event) { return true }
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        let key = event.charactersIgnoringModifiers?.lowercased()
        if flags == .command, key == "c" {
            return NSApp.sendAction(#selector(NSText.copy(_:)), to: nil, from: self)
        }
        if flags.isEmpty && event.keyCode == KeyCode.escape {
            close()
            return true
        }
        return false
    }
}
