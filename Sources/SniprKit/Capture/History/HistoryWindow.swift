import AppKit
import SwiftUI

/// The history window: the kept captures, newest first. Double-click or Return edits one with its
/// annotations; the context menu also copies, pins or deletes it.
final class HistoryWindowController {
    private let captures: CaptureCoordinator
    private var window: NSWindow?

    init(captures: CaptureCoordinator) {
        self.captures = captures
    }

    func show() {
        if window == nil {
            let view = HistoryView(history: captures.history) { [weak self] entry, action in
                self?.perform(action, on: entry)
            }
            let window = StandardWindow(
                rootView: view, title: String(localized: "Capture History"),
                defaultSize: NSSize(width: 620, height: 480),
                style: [.miniaturizable, .resizable], autosaveName: "CaptureHistory")
            window.collectionBehavior = .moveToActiveSpace
            window.onClose = { [weak self] in self?.window = nil }
            self.window = window
        }
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }

    private func perform(_ action: OutputAction, on entry: CaptureHistory.Entry) {
        func reportFailure(_ error: Error) {
            Log.history.error("failed to open capture (\(error.diagnosticCode, privacy: .public))")
            NSAlert.present(message: String(localized: "Couldn’t open the capture"))
        }

        switch action {
        case .copy:
            Pasteboard.copyWhenReady(
                { [captures] in try await captures.history.capture(entry.id) },
                deliver: { capture in
                    if let capture { Pasteboard.copy(capture.image) }
                },
                onFailure: reportFailure)
        case .edit, .pin:
            Task { [captures] in
                do {
                    guard let capture = try await captures.history.capture(entry.id) else { return }
                    if action == .edit {
                        captures.openEditor(with: capture, from: .history, historyID: entry.id)
                    } else {
                        captures.pin(capture, captureID: entry.id)
                    }
                } catch {
                    reportFailure(error)
                }
            }
        default: assertionFailure("Unexpected history action")
        }
    }
}

private struct HistoryView: View {
    let history: CaptureHistory
    let perform: (CaptureHistory.Entry, OutputAction) -> Void
    @State private var selection: CaptureHistory.Entry.ID?
    @State private var confirmsClear = false

    private static let dateFormat: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateStyle = .short
        formatter.timeStyle = .short
        formatter.doesRelativeDateFormatting = true
        return formatter
    }()

    var body: some View {
        VStack(spacing: 0) {
            if history.listed.isEmpty {
                Text("No captures yet")
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 160), spacing: 16)], spacing: 16) {
                        ForEach(history.listed) { cell($0) }
                    }
                    .padding(16)
                }
                .focusable()
                .focusEffectDisabled()
                .onKeyPress(.return) { act(.edit) }
                .onDeleteCommand { selected.map(history.delete) }
            }
            Divider()
            HStack {
                Spacer()
                Button("Clear History…") { confirmsClear = true }
                    .disabled(history.listed.isEmpty)
            }
            .padding(12)
        }
        .frame(minWidth: 380, minHeight: 300)
        .confirmationDialog("Clear all capture history?", isPresented: $confirmsClear) {
            Button("Clear History", role: .destructive) { history.clear() }
        }
    }

    private var selected: CaptureHistory.Entry? {
        history.listed.first { $0.id == selection }
    }

    private func act(_ action: OutputAction) -> KeyPress.Result {
        guard let selected else { return .ignored }
        perform(selected, action)
        return .handled
    }

    private func cell(_ entry: CaptureHistory.Entry) -> some View {
        let isSelected = selection == entry.id
        return VStack(spacing: 6) {
            // The box sets the size; the whole thumbnail fits inside it.
            HistoryThumbnail(history: history, entry: entry)
                .frame(height: 110)
                .clipShape(.rect(cornerRadius: 6))
                .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(.separator))
                .padding(3)
                .overlay(
                    RoundedRectangle(cornerRadius: 8)
                        .strokeBorder(Color.accentColor, lineWidth: 2)
                        .opacity(isSelected ? 1 : 0))
            Text(Self.dateFormat.string(from: entry.date))
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .contentShape(.rect)
        .onTapGesture(count: 2) { perform(entry, .edit) }
        .simultaneousGesture(TapGesture().onEnded { selection = entry.id })
        .contextMenu {
            Button("Edit") { perform(entry, .edit) }
            Button("Copy") { perform(entry, .copy) }
            Button("Pin") { perform(entry, .pin) }
            Divider()
            Button("Delete") { history.delete(entry) }
        }
    }
}

private struct HistoryThumbnail: View {
    let history: CaptureHistory
    let entry: CaptureHistory.Entry
    @State private var thumbnail: NSImage?

    var body: some View {
        Color.secondary.opacity(0.1)
            .overlay {
                if let thumbnail {
                    Image(nsImage: thumbnail).resizable().scaledToFit().padding(6)
                }
            }
            .task(id: entry.id) {
                let image = await history.thumbnail(entry)
                if !Task.isCancelled { thumbnail = image }
            }
    }
}
