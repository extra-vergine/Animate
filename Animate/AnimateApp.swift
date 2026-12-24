import AppKit
import SwiftUI

@main
struct AnimateApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var model = AnimateModel.shared

    var body: some Scene {
        Window("Animate", id: "main") {
            ContentView()
                .environmentObject(model)
                .frame(minWidth: 980, minHeight: 600)
        }
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("Open…") { model.showOpenPanel() }
                    .keyboardShortcut("o")
            }
            CommandGroup(after: .newItem) {
                Button("Export Movie…") { model.export() }
                    .keyboardShortcut("e")
                    .disabled(!model.hasModel || model.isExporting)
            }
        }
        Settings {
            SettingsView()
        }
    }
}

/// Opens USD files dropped on the Dock icon or opened from Finder with Animate, and asks before quitting stops an export.
final class AppDelegate: NSObject, NSApplicationDelegate {
    func application(_ application: NSApplication, open urls: [URL]) {
        guard let url = urls.first(where: ModelLoader.canOpen) else { return }
        Task { @MainActor in AnimateModel.shared.open(url) }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }

    /// Waits until a stopped export has deleted its unfinished movie before the app quits.
    /// The window asks first (see ContentView); the alert here is for a quit that the window did not ask about.
    /// The export keeps running while the question is open, so it may have ended by the time of the answer.
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        let model = AnimateModel.shared
        if model.exportNeedsConfirmation {
            let alert = NSAlert()
            alert.messageText = "Stop the export and quit?"
            alert.informativeText = "Quitting stops the export and deletes the unfinished movie."
            alert.addButton(withTitle: "Keep Exporting")
            alert.addButton(withTitle: "Stop Export and Quit").hasDestructiveAction = true
            guard alert.runModal() == .alertSecondButtonReturn else { return .terminateCancel }
            model.cancelExport()
        }
        guard model.isExporting else { return .terminateNow }
        Task {
            await model.waitForExportToEnd()
            sender.reply(toApplicationShouldTerminate: true)
        }
        return .terminateLater
    }
}
