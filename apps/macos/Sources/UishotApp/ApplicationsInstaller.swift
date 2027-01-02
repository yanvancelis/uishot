import AppKit
import Foundation

@MainActor
enum ApplicationsInstaller {
    private static let suppressKey = "suppressMoveToApplicationsPrompt"

    static func promptMoveToApplicationsIfNeeded() {
        let sourceURL = Bundle.main.bundleURL.standardizedFileURL
        guard sourceURL.pathExtension.lowercased() == "app" else { return }

        let path = sourceURL.path
        let homeApps = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Applications", isDirectory: true)
            .path

        if path.hasPrefix("/Applications/") || path.hasPrefix(homeApps + "/") {
            return
        }

        // Nunca incomodar durante execução local de desenvolvimento.
        if path.contains("/dist/uishot.app")
            || path.contains("/.build/")
            || path.contains("/DerivedData/")
            || path.contains("/Code/") {
            return
        }

        let isMountedDMG = path.hasPrefix("/Volumes/")
        if !isMountedDMG && UserDefaults.standard.bool(forKey: suppressKey) {
            return
        }

        let destURL = URL(fileURLWithPath: "/Applications/uishot.app", isDirectory: true)
        let alreadyExists = FileManager.default.fileExists(atPath: destURL.path)

        let alert = NSAlert()
        alert.alertStyle = .informational
        alert.messageText = alreadyExists
            ? "Substituir o uishot em Aplicativos?"
            : "Mover o uishot para Aplicativos?"
        alert.informativeText = alreadyExists
            ? "Já existe uma cópia do uishot em /Applications. Deseja substituir pela versão atual e reiniciar a partir de lá?"
            : "Executar o uishot a partir da pasta Aplicativos garante atualizações com um clique e evita abrir a imagem de instalação toda vez."
        alert.addButton(withTitle: alreadyExists ? "Mover e substituir" : "Mover para Aplicativos")
        alert.addButton(withTitle: "Agora não")

        if !isMountedDMG {
            alert.showsSuppressionButton = true
            alert.suppressionButton?.title = "Não perguntar novamente"
        }

        let response = alert.runModal()
        if !isMountedDMG && alert.suppressionButton?.state == .on {
            UserDefaults.standard.set(true, forKey: suppressKey)
        }

        guard response == .alertFirstButtonReturn else { return }
        installAndRelaunch(from: sourceURL, to: destURL, isMountedDMG: isMountedDMG)
    }

    private static func installAndRelaunch(from sourceURL: URL, to destURL: URL, isMountedDMG: Bool) {
        let fm = FileManager.default
        let appsDir = destURL.deletingLastPathComponent()
        let stagingURL = appsDir.appendingPathComponent(".uishot-install-\(UUID().uuidString).app", isDirectory: true)

        var success = false
        var errorMessage: String?

        if fm.isWritableFile(atPath: appsDir.path) {
            do {
                try runProcess("/usr/bin/ditto", [sourceURL.path, stagingURL.path])
                try? runProcess("/usr/bin/xattr", ["-cr", stagingURL.path])
                if fm.fileExists(atPath: destURL.path) {
                    try fm.removeItem(at: destURL)
                }
                try fm.moveItem(at: stagingURL, to: destURL)
                success = true
            } catch {
                try? fm.removeItem(at: stagingURL)
                errorMessage = error.localizedDescription
            }
        } else {
            let srcEsc = shellEscape(sourceURL.path)
            let stgEsc = shellEscape(stagingURL.path)
            let dstEsc = shellEscape(destURL.path)
            let shellCmd = "/usr/bin/ditto \(srcEsc) \(stgEsc) && (/usr/bin/xattr -cr \(stgEsc) || true) && /bin/rm -rf \(dstEsc) && /bin/mv \(stgEsc) \(dstEsc)"
            let appleScript = "do shell script \"\(appleScriptEscape(shellCmd))\" with administrator privileges"
            do {
                try runProcess("/usr/bin/osascript", ["-e", appleScript])
                success = true
            } catch {
                errorMessage = "Não foi possível instalar em /Applications. Tente arrastar o uishot manualmente."
            }
        }

        guard success else {
            let fail = NSAlert()
            fail.alertStyle = .warning
            fail.messageText = "Não foi possível mover o uishot"
            fail.informativeText = errorMessage ?? "Tente arrastar o uishot manualmente para a pasta Aplicativos."
            fail.runModal()
            return
        }

        if !isMountedDMG {
            try? fm.trashItem(at: sourceURL, resultingItemURL: nil)
        }

        let openTask = Process()
        openTask.executableURL = URL(fileURLWithPath: "/usr/bin/open")
        openTask.arguments = ["-n", destURL.path]
        try? openTask.run()

        StudioViewModel.shared.alreadyConfirmedClose = true
        NSApp.terminate(nil)
    }

    private static func runProcess(_ executable: String, _ arguments: [String]) throws {
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: executable)
        proc.arguments = arguments
        let errPipe = Pipe()
        proc.standardError = errPipe
        try proc.run()
        proc.waitUntilExit()
        if proc.terminationStatus != 0 {
            let data = errPipe.fileHandleForReading.readDataToEndOfFile()
            let detail = String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            throw NSError(
                domain: "com.yanvancelis.uishot.installer",
                code: Int(proc.terminationStatus),
                userInfo: [NSLocalizedDescriptionKey: detail.isEmpty ? "Falha ao executar \(executable)." : detail]
            )
        }
    }

    private static func shellEscape(_ value: String) -> String {
        "'" + value.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }

    private static func appleScriptEscape(_ value: String) -> String {
        value
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
    }
}
