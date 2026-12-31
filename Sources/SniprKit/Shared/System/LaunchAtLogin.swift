import ServiceManagement

/// "Launch at login" via the system's login items. `isEnabled` always reads the real state, so a change
/// made in System Settings → General → Login Items shows up too.
enum LaunchAtLogin {
    static var isEnabled: Bool { SMAppService.mainApp.status == .enabled }

    static func setEnabled(_ enabled: Bool) throws {
        if enabled { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
    }
}
