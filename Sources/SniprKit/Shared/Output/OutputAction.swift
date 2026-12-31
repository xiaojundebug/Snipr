/// What the user does with a finished capture.
enum OutputAction {
    case copy, save, pin
    /// Recognize the text in it, then show it in a window or copy it, as Settings choose.
    case recognizeText
    /// Continue annotating in the image editor.
    case edit
}
