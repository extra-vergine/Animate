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

/// Opens USD files dropped on the Dock icon or opened from Finder with Animate.
final class AppDelegate: NSObject, NSApplicationDelegate {
    func application(_ application: NSApplication, open urls: [URL]) {
        guard let url = urls.first(where: ModelLoader.canOpen) else { return }
        Task { @MainActor in AnimateModel.shared.open(url) }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}
