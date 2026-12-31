import Foundation
import OSLog

nonisolated enum Log {
    private static let subsystem = Bundle.main.bundleIdentifier ?? "Snipr"

    static let app = Logger(subsystem: subsystem, category: "App")
    static let capture = Logger(subsystem: subsystem, category: "Capture")
    static let output = Logger(subsystem: subsystem, category: "Output")
    static let history = Logger(subsystem: subsystem, category: "History")
    static let settings = Logger(subsystem: subsystem, category: "Settings")
}

extension ContinuousClock.Instant {
    nonisolated var elapsedMilliseconds: Int {
        Int((duration(to: .now) / .milliseconds(1)).rounded())
    }
}

extension Error {
    /// Exclude localized descriptions and user data such as file paths.
    nonisolated var diagnosticCode: String {
        let error = self as NSError
        return "\(error.domain), code: \(error.code)"
    }
}
