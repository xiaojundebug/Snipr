import CoreGraphics
import SwiftUI
import VisionKit

/// Finds the text in an image, on the device, with Live Text.
enum TextRecognizer {
    /// The languages it reads, by Live Text id ("ja-JP"), named in the user's language, in name order.
    static let languages: [(id: String, name: String)] = {
        let all = ImageAnalyzer.supportedTextRecognitionLanguages.map { ($0, Locale.Language(identifier: $0)) }
        return all.map { id, language in
            let code = language.languageCode?.identifier ?? id
            let scripts = all.filter { $0.1.languageCode == language.languageCode }.count
            let named =
                scripts > 1 ? [code, language.script?.identifier].compactMap { $0 }.joined(separator: "-") : code
            return (id, Locale.current.localizedString(forIdentifier: named) ?? id)
        }
        .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }()

    private static let analyzer = ImageAnalyzer()

    /// The text in an image and where it is; detected when `language` is nil.
    static func analysis(of image: CGImage, language: String?) async throws -> ImageAnalysis {
        var configuration = ImageAnalyzer.Configuration([.text])
        if let language, languages.contains(where: { $0.id == language }) {
            // English too, for the Latin words that turn up in any language.
            configuration.locales = language == "en-US" ? [language] : [language, "en-US"]
        } else if language != nil {
            Log.capture.warning("failed to use configured recognition language; using automatic detection")
        }
        let start = ContinuousClock.now
        let analysis = try await analyzer.analyze(image, orientation: .up, configuration: configuration)
        Log.capture.debug("recognized text in \(start.elapsedMilliseconds) ms")
        return analysis
    }

    /// The image's text in reading order, a line per paragraph; empty if there is none.
    static func text(in image: CGImage, language: String?) async throws -> String {
        try await analysis(of: image, language: language).transcript
    }
}

/// Chooses the language to read text in; nil detects it.
struct RecognitionLanguagePicker: View {
    let title: String
    @Binding var language: String?

    var body: some View {
        Picker(title, selection: $language) {
            Text("Automatic").tag(String?.none)
            Divider()
            ForEach(TextRecognizer.languages, id: \.id) { id, name in
                Text(name).tag(Optional(id))
            }
        }
    }
}
