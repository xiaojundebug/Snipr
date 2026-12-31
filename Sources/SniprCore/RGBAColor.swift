import CoreGraphics

/// An sRGB color, independent of light / dark appearance, so annotations look the same in every capture.
public struct RGBAColor: Hashable, Codable, Sendable {
    public var red, green, blue, alpha: CGFloat

    public init(red: CGFloat, green: CGFloat, blue: CGFloat, alpha: CGFloat = 1) {
        self.red = red
        self.green = green
        self.blue = blue
        self.alpha = alpha
    }

    /// An opaque color from a 24-bit hex value, as design tools show it: `RGBAColor(hex: 0xFF5A68)`.
    public init(hex: UInt32) {
        self.init(
            red: CGFloat(hex >> 16 & 0xFF) / 255, green: CGFloat(hex >> 8 & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255)
    }

    public static let white = RGBAColor(red: 1, green: 1, blue: 1)
    public static let black = RGBAColor(red: 0, green: 0, blue: 0)

    public var cgColor: CGColor { CGColor(srgbRed: red, green: green, blue: blue, alpha: alpha) }

    /// Relative luminance (Rec. 709 weights), 0 for black to 1 for white.
    public var luminance: CGFloat { 0.2126 * red + 0.7152 * green + 0.0722 * blue }
}
