import AppKit

/// Snipr's long-lived parts, created once at launch. This is the one place that decides what depends on
/// what; everything else receives its collaborators.
final class SniprApp {
    static let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0.1.0"
    static let build = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "1"
    private static let showSettingsArgument = "--show-settings"
    private let preferences: Preferences
    private let shortcuts: ShortcutRegistry
    private let captures: CaptureCoordinator
    private let settings: SettingsWindowController
    private let statusBar: StatusBarController

    init() {
        let store = UserDefaults.standard
        let preferences = Preferences(store: store)
        let hotKeys = HotKeyCenter()
        let history = CaptureHistory(preferences: preferences)
        let pins = PinManager(preferences: preferences)
        let shortcuts = ShortcutRegistry(preferences: preferences, hotKeys: hotKeys)
        let settings = SettingsWindowController(preferences: preferences, shortcuts: shortcuts, history: history)
        let captures = CaptureCoordinator(
            preferences: preferences, toolPreferences: ToolPreferences(store: store),
            history: history, pins: pins, hotKeys: hotKeys,
            showSettings: settings.show)
        self.preferences = preferences
        self.shortcuts = shortcuts
        self.captures = captures
        self.settings = settings
        statusBar = StatusBarController(
            captures: captures, pins: pins, preferences: preferences, settings: settings,
            about: AboutWindowController(), history: HistoryWindowController(captures: captures))
    }

    func start() {
        Log.app.info("started Snipr \(Self.version, privacy: .public) (\(Self.build, privacy: .public))")
        preferences.appearance.apply()
        shortcuts.start { [captures] action in
            switch action {
            case .captureArea: captures.beginAreaCapture(.image)
            case .scrollingCapture: captures.beginScrollingSelection()
            case .captureText: captures.beginAreaCapture(.text)
            }
        }
        if ScreenRecordingPermission.isGranted {
            Task { await ScreenCapturer.prewarm() }
            if CommandLine.arguments.contains(Self.showSettingsArgument) { settings.show() }
        } else {
            ScreenRecordingPermission.request()
            settings.show()
        }
    }

    /// Wait for termination (including pending history writes) before opening the app again.
    static func relaunchAndShowSettings() {
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/bin/sh")
        task.arguments =
            [
                "-c", #"while kill -0 "$0" 2>/dev/null; do sleep 0.1; done; exec /usr/bin/open "$@""#,
                String(ProcessInfo.processInfo.processIdentifier), Bundle.main.bundlePath,
                "--args", showSettingsArgument,
            ]
        do {
            try task.run()
            NSApp.terminate(nil)
        } catch {
            Log.app.error("failed to relaunch app (\(error.diagnosticCode, privacy: .public))")
        }
    }
}

public final class AppDelegate: NSObject, NSApplicationDelegate {
    private var app: SniprApp?

    override public init() { super.init() }

    public func applicationDidFinishLaunching(_ notification: Notification) {
        let app = SniprApp()
        app.start()
        self.app = app
    }

    public func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        Task {
            await CaptureHistory.flush()
            sender.reply(toApplicationShouldTerminate: true)
        }
        return .terminateLater
    }
}
