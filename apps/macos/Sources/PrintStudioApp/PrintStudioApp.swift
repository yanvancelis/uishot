import AppKit
import SwiftUI

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }
}

@main
struct PrintStudioApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @State private var vm = StudioViewModel()

    var body: some Scene {
        WindowGroup("Print Studio") {
            ContentView(vm: vm)
                .frame(minWidth: 980, minHeight: 640)
        }
        .windowToolbarStyle(.unified)
        .defaultSize(width: 1320, height: 860)
        .commands {
            CommandGroup(replacing: .newItem) {}
            CommandMenu("Captura") {
                Button("Capturar lote") {
                    vm.startCapture()
                }
                .keyboardShortcut("r", modifiers: [.command])
                .disabled(vm.isBusy || !vm.canCapture)

                Button("Cancelar captura") {
                    vm.cancelCapture()
                }
                .keyboardShortcut(".", modifiers: [.command])
                .disabled(!vm.isBusy)

                Divider()

                Button("Exportar ZIP…") {
                    vm.exportAllZip()
                }
                .keyboardShortcut("s", modifiers: [.command])
                .disabled(vm.shots.isEmpty)

                Divider()

                Button("Focar endereço") {
                    vm.focusUrlTrigger += 1
                }
                .keyboardShortcut("l", modifiers: [.command])

                Button("Recarregar preview") {
                    vm.reloadPreview()
                }
                .keyboardShortcut("r", modifiers: [.command, .shift])
                .disabled(!vm.isLiveActive)
            }
        }
    }
}
