import AppKit
import SniprCore

/// Reads the text in a capture: shows it to check and copy, or copies it straight away, as the
/// preferences say.
final class TextCapture {
    private let preferences: Preferences
    private var window: TextResultWindow?
    private var copying: Task<Void, Never>?

    init(preferences: Preferences) {
        self.preferences = preferences
    }

    func recognizeText(in image: CapturedImage) {
        guard preferences.capturedTextAction == .showInWindow else {
            let language = preferences.textLanguage
            copying = Pasteboard.copyWhenReady {
                try await TextRecognizer.text(in: image.cgImage, language: language)
            } deliver: { text in
                if text.isEmpty {
                    NSAlert.present(message: String(localized: "No text found"), style: .informational)
                } else {
                    Pasteboard.copy(text)
                }
            } onFailure: { error in
                Log.capture.error("failed to recognize text (\(error.diagnosticCode, privacy: .public))")
                NSAlert.present(message: String(localized: "Couldn’t recognize text"))
            }
            return
        }
        copying?.cancel()
        window?.close()
        let window = TextResultWindow(image: image, language: preferences.textLanguage) { Pasteboard.copy($0) }
        window.onClose = { [weak self, weak window] in
            if self?.window === window { self?.window = nil }
        }
        self.window = window
        window.show()
    }
}
