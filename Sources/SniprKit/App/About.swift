import AppKit
import SwiftUI

final class AboutWindowController: NSObject {
    private var window: NSWindow?

    func show() {
        if window == nil {
            let window = StandardWindow(
                rootView: AboutView(), title: String(localized: "About Snipr"), style: [.fullSizeContentView],
                autosaveName: "About")
            window.titlebarAppearsTransparent = true
            window.isMovableByWindowBackground = true
            window.collectionBehavior = .moveToActiveSpace
            window.onClose = { [weak self] in self?.window = nil }
            self.window = window
        }
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }
}

/// The "About Snipr" window: icon, name, version (from Info.plist), a short description and copyright.
private struct AboutView: View {
    static var version: String {
        String(localized: "Version \(SniprApp.version) (\(SniprApp.build))")
    }

    var body: some View {
        VStack(spacing: 0) {
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .frame(width: 96, height: 96)
                .padding(.bottom, 6)
            Text(verbatim: "Snipr")
                .font(.system(size: 22, weight: .semibold))
            Text(Self.version)
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
                .padding(.top, 2)
                .textSelection(.enabled)
            Text("A lightweight screenshot and annotation tool for macOS.")
                .font(.system(size: 13))
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 14)
            Text(verbatim: "© 2026 Snipr")
                .font(.system(size: 11))
                .foregroundStyle(.tertiary)
                .padding(.top, 14)
        }
        .padding(.horizontal, 32)
        .padding(.vertical, 28)
        .frame(width: 320)
    }
}
