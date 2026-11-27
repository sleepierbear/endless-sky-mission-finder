import AppKit
import ESCore
import SwiftUI

@main
struct MissionFinderApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @State private var model = AppModel()

    var body: some Scene {
        WindowGroup("Endless Sky Mission Finder") {
            ContentView()
                .environment(model)
                .frame(minWidth: 980, minHeight: 560)
                .task { model.reload() }
        }
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("Open Save…") { model.chooseSave() }
                    .keyboardShortcut("o")
                Menu("Open Recent Save") {
                    ForEach(GamePaths.allSaves(), id: \.self) { url in
                        Button(url.deletingPathExtension().lastPathComponent) { model.useSave(url) }
                    }
                }
                Button("Choose Game Data…") { model.chooseGameData() }
                    .keyboardShortcut("o", modifiers: [.command, .shift])
                Divider()
                Button("Export CSV…") { model.exportCSV() }
                    .keyboardShortcut("e")
                    .disabled(model.result == nil)
            }
            CommandGroup(after: .toolbar) {
                Button("Reload") { model.reload() }
                    .keyboardShortcut("r")
                Toggle("Show Mission Names (Spoilers)", isOn: Binding(
                    get: { model.showMissionNames },
                    set: { model.showMissionNames = $0 }))
                    .keyboardShortcut("n", modifiers: [.command, .shift])
            }
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        // Needed when launched with `swift run` rather than from a bundled .app.
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}
