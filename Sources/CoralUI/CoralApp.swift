import AppKit
import CoralCore
import SwiftUI

/// The Coral window app. Closing the window leaves the app in the Dock; only Quit ends the
/// interface, and neither closing nor quitting ever changes the switch.
public struct CoralApp: App {
    @NSApplicationDelegateAdaptor(CoralAppDelegate.self) private var delegate
    @State private var store = CoralStore()

    public init() {}

    public var body: some Scene {
        Window("Coral", id: "coral") {
            CoralWindow(store: store)
        }
        .defaultSize(width: 1060, height: 700)
        .commands { CoralCommands(store: store) }

        Settings {
            CoralSettingsView(store: store)
        }

        Window("About Coral", id: "about") {
            CoralAboutView()
        }
        .windowResizability(.contentSize)
    }
}

final class CoralAppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        NSApp.applicationIconImage = BrandMark.nsImage
        NSApp.activate(ignoringOtherApps: true)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }
}

/// Coral, View and Help menus for this slice. Standard Edit, Window and File menus stay
/// SwiftUI's; section shortcuts mirror the sidebar order.
struct CoralCommands: Commands {
    @Bindable var store: CoralStore
    @Environment(\.openWindow) private var openWindow

    var body: some Commands {
        CommandGroup(replacing: .appInfo) {
            Button("About Coral") { openWindow(id: "about") }
            SettingsLink {
                Text("Settings…")
            }
            .keyboardShortcut(",", modifiers: .command)
            Divider()
            Button("Quit Coral") { NSApp.terminate(nil) }
                .keyboardShortcut("q", modifiers: .command)
        }
        CommandMenu("View") {
            ForEach(Array(CoralSection.allCases.enumerated()), id: \.offset) { index, section in
                Button(section.title) { store.section = section }
                    .keyboardShortcut(
                        KeyEquivalent(Character(String(index + 1))), modifiers: .command)
            }
            Divider()
            Button("Refresh") { Task { await store.refreshAll() } }
                .keyboardShortcut("r", modifiers: .command)
            Button("Show/Hide Inspector") { store.inspectorShown.toggle() }
                .keyboardShortcut("i", modifiers: [.command, .option])
                .disabled(store.section != .activity && store.section != .rules)
        }
        CommandMenu("Help") {
            Button("Coral Help") { store.section = .help }
            Link(
                "Policy Guide",
                destination: URL(string: "https://github.com/Aureuma/coral/blob/main/docs/policy.md")!)
            Link("Release Notes", destination: URL(string: "https://github.com/Aureuma/coral/releases")!)
        }
    }
}
