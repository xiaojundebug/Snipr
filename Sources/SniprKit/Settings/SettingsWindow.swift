import AppKit
import Combine
import SwiftUI

final class SettingsWindowController {
    private let preferences: Preferences
    private let shortcuts: ShortcutRegistry
    private let history: CaptureHistory
    private var window: NSWindow?

    init(preferences: Preferences, shortcuts: ShortcutRegistry, history: CaptureHistory) {
        self.preferences = preferences
        self.shortcuts = shortcuts
        self.history = history
    }

    func show() {
        if window == nil {
            let view = SettingsView(preferences: preferences, shortcuts: shortcuts, history: history)
            let window = SettingsWindow(
                rootView: view, title: String(localized: "Snipr Settings"), autosaveName: "Settings")
            window.collectionBehavior = .moveToActiveSpace
            window.onClose = { [weak self] in self?.window = nil }
            self.window = window
        }
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }
}

final class SettingsWindow: StandardWindow {
    override func sendEvent(_ event: NSEvent) {
        // Clicking a form label or empty space doesn't normally change the first responder.
        if event.type == .leftMouseDown, let recorder = firstResponder as? ShortcutRecorderView,
            !recorder.bounds.contains(recorder.convert(event.locationInWindow, from: nil))
        {
            makeFirstResponder(nil)
        }
        super.sendEvent(event)
    }

    override func resignKey() {
        if firstResponder is ShortcutRecorderView { makeFirstResponder(nil) }
        super.resignKey()
    }

    override func close() {
        if firstResponder is ShortcutRecorderView { makeFirstResponder(nil) }
        super.close()
    }
}

private struct SettingsView: View {
    @Bindable var preferences: Preferences
    let shortcuts: ShortcutRegistry
    let history: CaptureHistory
    @State private var recordingAction: ShortcutAction?
    @State private var shortcutError: String?
    @State private var hasPermission = ScreenRecordingPermission.isGranted
    @State private var launchAtLogin = LaunchAtLogin.isEnabled
    @State private var launchError: String?

    var body: some View {
        Form {
            if !hasPermission {
                Section {
                    VStack(alignment: .leading, spacing: 8) {
                        Label {
                            Text("Screen Recording Permission Required").font(.headline)
                        } icon: {
                            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                        }
                        Text(
                            "Snipr needs Screen Recording permission to capture your screen. Allow access in System Settings, then relaunch Snipr."
                        )
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                        HStack {
                            Spacer()
                            Button("Open System Settings") { ScreenRecordingPermission.openSystemSettings() }
                            Button("Relaunch Snipr") { SniprApp.relaunchAndShowSettings() }
                        }
                    }
                }
            }

            Section("General") {
                Picker("Appearance", selection: $preferences.appearance) {
                    ForEach(AppearanceMode.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
                Toggle(
                    "Launch at login",
                    isOn: Binding(
                        get: { launchAtLogin },
                        set: { value in
                            do {
                                try LaunchAtLogin.setEnabled(value)
                                launchError = nil
                            } catch {
                                Log.settings.error(
                                    "failed to change login item (\(error.diagnosticCode, privacy: .public))")
                                launchError = String(localized: "Couldn’t change the launch at login setting")
                            }
                            launchAtLogin = LaunchAtLogin.isEnabled  // the system's actual state
                        }))
                if let launchError {
                    Text(launchError).font(.caption).foregroundStyle(.red)
                }
            }

            Section("Shortcuts") {
                ForEach(ShortcutAction.allCases, id: \.self) { action in
                    // Plain HStack: LabeledContent aligns by text baseline, which AppKit-backed views lack.
                    // The hint sits beside the recorder, so showing it never moves the rows below.
                    HStack(spacing: 8) {
                        Text(action.title)
                        Spacer()
                        if recordingAction == action {
                            Text(shortcutError ?? String(localized: "Esc to cancel, ⌫ to clear"))
                                .font(.caption)
                                .foregroundStyle(shortcutError == nil ? Color.secondary : Color.red)
                                .lineLimit(1)
                        } else if shortcuts.unavailable.contains(action) {
                            Text("Shortcut unavailable").font(.caption).foregroundStyle(.red).lineLimit(1)
                        }
                        ShortcutRecorder(
                            shortcut: preferences.shortcut(for: action),
                            onChange: { shortcuts.update(action, to: $0) },
                            onRecording: { isRecording in
                                recordingAction = isRecording ? action : nil
                                shortcutError = nil
                                // Pressing an existing shortcut should record it, not fire it.
                                isRecording ? shortcuts.suspend() : shortcuts.resume()
                            },
                            onError: { shortcutError = $0 })
                    }
                }
            }

            Section("Capture") {
                saveLocationPicker
                HistoryLimitRow(preferences: preferences, history: history)
                Toggle("Exit capture after copying a color (C)", isOn: $preferences.closesAfterCopyingColor)
                    .help(
                        "Before selecting an area, press C to copy the color under the pointer and exit capture mode."
                    )
            }

            Section("Text Recognition") {
                RecognitionLanguagePicker(title: String(localized: "Language"), language: $preferences.textLanguage)
                Picker("After recognition", selection: $preferences.capturedTextAction) {
                    ForEach(CapturedTextAction.allCases) { Text($0.title).tag($0) }
                }
            }
        }
        .formStyle(.grouped)
        .scrollBounceBehavior(.basedOnSize)
        .frame(width: 520)
        .frame(maxHeight: NSScreen.main.map { $0.visibleFrame.height - 60 })
        .fixedSize(horizontal: false, vertical: true)
        // The user may have changed Screen Recording access in System Settings.
        .onAppear(perform: refreshPermission)
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            refreshPermission()
        }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didBecomeKeyNotification)) { _ in
            refreshPermission()
        }
    }

    @ViewBuilder private var saveLocationPicker: some View {
        let path = preferences.saveDirectory.path
        let picker = Picker("Save to", selection: saveLocation) {
            Text(verbatim: (path as NSString).abbreviatingWithTildeInPath)
                .lineLimit(1).truncationMode(.middle)
                .tag(SaveLocation.folder)
            Text("Ask Every Time").tag(SaveLocation.ask)
            Divider()
            Text("Choose Folder…").tag(SaveLocation.choose)
        }
        if preferences.askWhereToSave {
            picker
        } else {
            picker.help(path)
        }
    }

    private enum SaveLocation: Hashable { case folder, ask, choose }

    private var saveLocation: Binding<SaveLocation> {
        Binding(
            get: { preferences.askWhereToSave ? .ask : .folder },
            set: { value in
                switch value {
                case .folder: preferences.askWhereToSave = false
                case .ask: preferences.askWhereToSave = true
                case .choose: if chooseFolder() { preferences.askWhereToSave = false }
                }
            })
    }

    private func refreshPermission() { hasPermission = ScreenRecordingPermission.isGranted }

    /// Returns true if a folder was picked.
    @discardableResult
    private func chooseFolder() -> Bool {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.allowsMultipleSelection = false
        panel.directoryURL = preferences.saveDirectory
        panel.prompt = String(localized: "Choose")
        guard panel.runModal() == .OK, let url = panel.url else { return false }
        preferences.saveDirectory = url
        return true
    }
}

private struct HistoryLimitRow: View {
    let preferences: Preferences
    let history: CaptureHistory
    @State private var edit = HistoryLimitEdit()
    @FocusState private var focused: Bool

    var body: some View {
        LabeledContent("Captures to keep in history") {
            HStack(spacing: 6) {
                TextField(
                    "",
                    text: Binding(get: { edit.draft ?? String(preferences.historyLimit) }, set: { edit.draft = $0 })
                )
                .accessibilityLabel("Captures to keep in history")
                .textFieldStyle(.roundedBorder)
                .multilineTextAlignment(.trailing)
                .frame(width: 48)
                .focused($focused)
                .onSubmit { edit.submit(to: preferences, history: history) }
                .onChange(of: focused) { _, isFocused in
                    if !isFocused { edit.submit(to: preferences, history: history) }
                }
                .onExitCommand {
                    edit.draft = nil
                    focused = false
                }
                Stepper(
                    "Captures to keep in history",
                    value: Binding(
                        get: { edit.proposedLimit ?? preferences.historyLimit },
                        set: { value in
                            edit.draft = String(value)
                            edit.submit(to: preferences, history: history)
                        }),
                    in: Preferences.historyLimits
                ).labelsHidden()
            }
        }
        .help("Up to \(Preferences.historyLimits.upperBound); 0 keeps none.")
        .alert("Clear and disable history?", isPresented: $edit.confirmsDisable) {
            Button("Clear and Disable", role: .destructive) { preferences.historyLimit = 0 }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("All captures in history will be removed. New captures won’t be kept.")
        }
    }
}

/// Changing the saved limit trims history, so never publish partial input or an unconfirmed zero.
struct HistoryLimitEdit {
    var draft: String?
    var confirmsDisable = false

    var proposedLimit: Int? {
        guard let draft, let value = Int(draft.trimmingCharacters(in: .whitespacesAndNewlines)), value >= 0 else {
            return nil
        }
        return min(value, Preferences.historyLimits.upperBound)
    }

    mutating func submit(to preferences: Preferences, history: CaptureHistory) {
        defer { draft = nil }
        guard !confirmsDisable, let limit = proposedLimit, limit != preferences.historyLimit else { return }
        if limit == 0 && !history.listed.isEmpty {
            confirmsDisable = true
        } else {
            preferences.historyLimit = limit
        }
    }
}
