import AppKit
import CryptoKit
import Foundation

struct AppUpdateInfo: Equatable, Sendable {
    let version: String
    let tagName: String
    let title: String
    let notes: String
    let assetName: String
    let downloadURL: URL
    let expectedSize: Int64
    let expectedSha256: String?
    let releasePageURL: URL
}

enum UpdateCheckState: Equatable {
    case idle
    case checking
    case upToDate
    case available(AppUpdateInfo)
    case downloading(progress: Double, detail: String)
    case installing
    case failed(String)
}

enum AppUpdaterError: LocalizedError {
    case invalidResponse
    case httpStatus(Int)
    case missingAsset(String)
    case checksumMismatch
    case invalidBundle
    case notRunningAsAppBundle
    case commandFailed(String)

    var errorDescription: String? {
        switch self {
        case .invalidResponse:
            return "Resposta inválida ao verificar atualizações."
        case .httpStatus(let code):
            return "Não foi possível consultar atualizações (HTTP \(code))."
        case .missingAsset(let suffix):
            return "Nenhum pacote compatível (\(suffix)) foi encontrado nesta versão."
        case .checksumMismatch:
            return "Falha na verificação de integridade (SHA-256) do pacote."
        case .invalidBundle:
            return "O pacote baixado não contém um aplicativo uishot válido."
        case .notRunningAsAppBundle:
            return "A atualização automática funciona apenas no aplicativo uishot.app."
        case .commandFailed(let detail):
            return detail
        }
    }
}

private struct GitHubReleaseResponse: Decodable {
    let tagName: String
    let name: String?
    let body: String?
    let htmlUrl: String
    let draft: Bool
    let prerelease: Bool
    let assets: [GitHubAsset]

    enum CodingKeys: String, CodingKey {
        case tagName = "tag_name"
        case name
        case body
        case htmlUrl = "html_url"
        case draft
        case prerelease
        case assets
    }
}

private struct GitHubAsset: Decodable {
    let name: String
    let browserDownloadUrl: String
    let size: Int64
    let digest: String?

    enum CodingKeys: String, CodingKey {
        case name
        case browserDownloadUrl = "browser_download_url"
        case size
        case digest
    }
}

enum AppUpdater {
    static let repoSlug = "yanvancelis/uishot"

    static var currentAppVersion: String {
        (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String) ?? "0.0.0"
    }

    static var expectedAssetSuffix: String {
        #if arch(arm64)
        return "-macos-arm64.zip"
        #elseif arch(x86_64)
        return "-macos-x86_64.zip"
        #else
        return "-macos-arm64.zip"
        #endif
    }

    static func normalizeVersion(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.hasPrefix("v") || trimmed.hasPrefix("V") {
            return String(trimmed.dropFirst())
        }
        return trimmed
    }

    static func isNewerVersion(_ candidate: String, than current: String) -> Bool {
        func parts(_ s: String) -> [Int] {
            let core = normalizeVersion(s).split(separator: "-", maxSplits: 1).first.map(String.init) ?? s
            return core.split(separator: ".").map { Int($0) ?? 0 }
        }
        let a = parts(candidate)
        let b = parts(current)
        let maxCount = max(a.count, b.count, 3)
        for i in 0..<maxCount {
            let av = i < a.count ? a[i] : 0
            let bv = i < b.count ? b[i] : 0
            if av != bv {
                return av > bv
            }
        }
        return false
    }

    private static var envToken: String? {
        let env = ProcessInfo.processInfo.environment
        if let t = env["UISHOT_GITHUB_TOKEN"], !t.isEmpty { return t }
        if let t = env["GITHUB_TOKEN"], !t.isEmpty { return t }
        return nil
    }

    private static func findGhCLI() -> String? {
        let candidates = ["/opt/homebrew/bin/gh", "/usr/local/bin/gh", "/usr/bin/gh"]
        return candidates.first { FileManager.default.isExecutableFile(atPath: $0) }
    }

    private static func runProcess(_ executable: String, args: [String]) async throws -> (status: Int32, stdout: Data, stderr: Data) {
        try await Task.detached(priority: .userInitiated) {
            let proc = Process()
            proc.executableURL = URL(fileURLWithPath: executable)
            proc.arguments = args
            let outPipe = Pipe()
            let errPipe = Pipe()
            proc.standardOutput = outPipe
            proc.standardError = errPipe
            try proc.run()
            let outData = outPipe.fileHandleForReading.readDataToEndOfFile()
            let errData = errPipe.fileHandleForReading.readDataToEndOfFile()
            proc.waitUntilExit()
            return (proc.terminationStatus, outData, errData)
        }.value
    }

    static func checkForUpdates() async throws -> AppUpdateInfo? {
        let releaseData = try await fetchLatestReleaseJSON()
        let release = try JSONDecoder().decode(GitHubReleaseResponse.self, from: releaseData)

        guard !release.draft, !release.prerelease else {
            return nil
        }

        let candidateVersion = normalizeVersion(release.tagName)
        guard isNewerVersion(candidateVersion, than: currentAppVersion) else {
            return nil
        }

        let suffix = expectedAssetSuffix
        guard let asset = release.assets.first(where: { $0.name.hasPrefix("uishot-") && $0.name.hasSuffix(suffix) }),
              let downloadURL = URL(string: asset.browserDownloadUrl),
              let pageURL = URL(string: release.htmlUrl) else {
            throw AppUpdaterError.missingAsset(suffix)
        }

        var expectedSha: String? = nil
        if let digest = asset.digest, digest.hasPrefix("sha256:") {
            expectedSha = String(digest.dropFirst("sha256:".count)).lowercased()
        } else if let sumsAsset = release.assets.first(where: { $0.name == "SHA256SUMS.txt" }),
                  let sumsURL = URL(string: sumsAsset.browserDownloadUrl) {
            expectedSha = await fetchSha256FromSums(url: sumsURL, tagName: release.tagName, assetName: asset.name)
        }

        return AppUpdateInfo(
            version: candidateVersion,
            tagName: release.tagName,
            title: release.name ?? "uishot v\(candidateVersion)",
            notes: release.body ?? "",
            assetName: asset.name,
            downloadURL: downloadURL,
            expectedSize: asset.size,
            expectedSha256: expectedSha,
            releasePageURL: pageURL
        )
    }

    private static func fetchLatestReleaseJSON() async throws -> Data {
        let url = URL(string: "https://api.github.com/repos/\(repoSlug)/releases/latest")!
        var req = URLRequest(url: url, timeoutInterval: 15)
        req.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        req.setValue("uishot/\(currentAppVersion)", forHTTPHeaderField: "User-Agent")
        if let token = envToken {
            req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        }

        do {
            let (data, response) = try await URLSession.shared.data(for: req)
            guard let http = response as? HTTPURLResponse else {
                throw AppUpdaterError.invalidResponse
            }
            if http.statusCode == 200 {
                return data
            }
            if [401, 403, 404].contains(http.statusCode), let gh = findGhCLI() {
                let res = try await runProcess(gh, args: ["api", "repos/\(repoSlug)/releases/latest"])
                if res.status == 0 {
                    return res.stdout
                }
            }
            throw AppUpdaterError.httpStatus(http.statusCode)
        } catch let err as AppUpdaterError {
            throw err
        } catch {
            if let gh = findGhCLI() {
                let res = try await runProcess(gh, args: ["api", "repos/\(repoSlug)/releases/latest"])
                if res.status == 0 {
                    return res.stdout
                }
            }
            throw error
        }
    }

    private static func fetchSha256FromSums(url: URL, tagName: String, assetName: String) async -> String? {
        var req = URLRequest(url: url, timeoutInterval: 12)
        req.setValue("uishot/\(currentAppVersion)", forHTTPHeaderField: "User-Agent")
        if let token = envToken {
            req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        }

        if let (data, response) = try? await URLSession.shared.data(for: req),
           let http = response as? HTTPURLResponse,
           http.statusCode == 200,
           let text = String(data: data, encoding: .utf8) {
            return parseSha256Sums(text: text, assetName: assetName)
        }

        if let gh = findGhCLI() {
            let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("uishot-sums-\(UUID().uuidString)", isDirectory: true)
            defer { try? FileManager.default.removeItem(at: tmp) }
            try? FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)
            if let res = try? await runProcess(gh, args: ["release", "download", tagName, "-R", repoSlug, "-p", "SHA256SUMS.txt", "-D", tmp.path]),
               res.status == 0,
               let text = try? String(contentsOf: tmp.appendingPathComponent("SHA256SUMS.txt"), encoding: .utf8) {
                return parseSha256Sums(text: text, assetName: assetName)
            }
        }

        return nil
    }

    static func parseSha256Sums(text: String, assetName: String) -> String? {
        for line in text.split(whereSeparator: \.isNewline) {
            let parts = line.split(whereSeparator: \.isWhitespace)
            guard parts.count >= 2 else { continue }
            let hash = String(parts[0]).lowercased()
            let file = String(parts[1]).trimmingCharacters(in: CharacterSet(charactersIn: "*"))
            if file == assetName || file.hasSuffix("/\(assetName)") {
                if hash.count == 64 {
                    return hash
                }
            }
        }
        return nil
    }

    static func downloadVerifyAndPrepare(
        _ info: AppUpdateInfo,
        onProgress: @escaping @Sendable (Double, String) -> Void
    ) async throws -> (stagingDir: URL, newAppURL: URL) {
        let fm = FileManager.default
        let stagingDir = fm.temporaryDirectory.appendingPathComponent("uishot-update-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: stagingDir, withIntermediateDirectories: true)

        do {
            let zipPath = stagingDir.appendingPathComponent(info.assetName)
            try await downloadAsset(info: info, to: zipPath, stagingDir: stagingDir, onProgress: onProgress)

            if let expected = info.expectedSha256?.lowercased(), !expected.isEmpty {
                let actual = try computeFileSha256(at: zipPath)
                if actual != expected {
                    throw AppUpdaterError.checksumMismatch
                }
            }

            let extractedDir = stagingDir.appendingPathComponent("extracted", isDirectory: true)
            try fm.createDirectory(at: extractedDir, withIntermediateDirectories: true)

            let dittoRes = try await runProcess("/usr/bin/ditto", args: ["-xk", zipPath.path, extractedDir.path])
            if dittoRes.status != 0 {
                throw AppUpdaterError.commandFailed("Falha ao descompactar a atualização.")
            }

            let newAppURL = extractedDir.appendingPathComponent("uishot.app", isDirectory: true)
            let executableURL = newAppURL.appendingPathComponent("Contents/MacOS/uishot")
            guard fm.fileExists(atPath: newAppURL.path), fm.isExecutableFile(atPath: executableURL.path) else {
                throw AppUpdaterError.invalidBundle
            }

            _ = try? await runProcess("/usr/bin/xattr", args: ["-cr", newAppURL.path])

            let signRes = try await runProcess("/usr/bin/codesign", args: ["--verify", "--deep", "--strict", newAppURL.path])
            if signRes.status != 0 {
                throw AppUpdaterError.commandFailed("A assinatura do pacote de atualização é inválida.")
            }

            return (stagingDir, newAppURL)
        } catch {
            try? fm.removeItem(at: stagingDir)
            throw error
        }
    }

    private static func downloadAsset(
        info: AppUpdateInfo,
        to zipPath: URL,
        stagingDir: URL,
        onProgress: @escaping @Sendable (Double, String) -> Void
    ) async throws {
        var req = URLRequest(url: info.downloadURL, timeoutInterval: 120)
        req.setValue("uishot/\(currentAppVersion)", forHTTPHeaderField: "User-Agent")
        if let token = envToken {
            req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        }

        let (bytes, response) = try await URLSession.shared.bytes(for: req)
        if let http = response as? HTTPURLResponse, http.statusCode == 200 {
            let total = http.expectedContentLength > 0 ? http.expectedContentLength : info.expectedSize
            FileManager.default.createFile(atPath: zipPath.path, contents: nil)
            let handle = try FileHandle(forWritingTo: zipPath)
            defer { try? handle.close() }

            var buffer = Data()
            buffer.reserveCapacity(128 * 1024)
            var downloaded: Int64 = 0
            var lastEmit: Int64 = 0

            for try await byte in bytes {
                buffer.append(byte)
                downloaded += 1
                if buffer.count >= 128 * 1024 {
                    try handle.write(contentsOf: buffer)
                    buffer.removeAll(keepingCapacity: true)
                    if downloaded - lastEmit >= 128 * 1024 {
                        lastEmit = downloaded
                        emitProgress(downloaded: downloaded, total: total, onProgress: onProgress)
                    }
                }
            }
            if !buffer.isEmpty {
                try handle.write(contentsOf: buffer)
            }
            emitProgress(downloaded: downloaded, total: total, onProgress: onProgress)
            return
        }

        // Fallback automático para repositório privado via gh CLI autenticado.
        if let http = response as? HTTPURLResponse, [401, 403, 404].contains(http.statusCode), let gh = findGhCLI() {
            onProgress(0, "Baixando via GitHub CLI…")
            let res = try await runProcess(gh, args: [
                "release", "download", info.tagName,
                "-R", repoSlug,
                "-p", info.assetName,
                "-D", stagingDir.path,
                "--clobber",
            ])
            if res.status == 0 && FileManager.default.fileExists(atPath: zipPath.path) {
                onProgress(1, "Pacote pronto")
                return
            }
            let errText = String(data: res.stderr, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            throw AppUpdaterError.commandFailed(errText.isEmpty ? "Falha ao baixar atualização." : errText)
        }

        let code = (response as? HTTPURLResponse)?.statusCode ?? 0
        throw AppUpdaterError.httpStatus(code)
    }

    private static func emitProgress(
        downloaded: Int64,
        total: Int64,
        onProgress: @Sendable (Double, String) -> Void
    ) {
        if total > 0 {
            let frac = min(1.0, max(0.0, Double(downloaded) / Double(total)))
            let dlMb = Double(downloaded) / (1024.0 * 1024.0)
            let totMb = Double(total) / (1024.0 * 1024.0)
            onProgress(frac, String(format: "%.1f / %.1f MB", dlMb, totMb))
        } else {
            let dlMb = Double(downloaded) / (1024.0 * 1024.0)
            onProgress(0, String(format: "%.1f MB", dlMb))
        }
    }

    static func computeFileSha256(at url: URL) throws -> String {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        var hasher = SHA256()
        while true {
            let chunk = try handle.read(upToCount: 1024 * 1024)
            guard let chunk, !chunk.isEmpty else { break }
            hasher.update(data: chunk)
        }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }

    private static func singleQuote(_ value: String) -> String {
        "'" + value.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }

    static func resolveInstallTargetURL() throws -> URL {
        let current = Bundle.main.bundleURL
        guard current.pathExtension.lowercased() == "app" else {
            throw AppUpdaterError.notRunningAsAppBundle
        }
        // Quando aberto de ~/Downloads (quarentena) ou DMG, o macOS monta em caminho somente-leitura.
        // Nesse caso instalamos diretamente em /Applications/uishot.app.
        if current.path.contains("/AppTranslocation/") || current.path.hasPrefix("/Volumes/") {
            return URL(fileURLWithPath: "/Applications/uishot.app", isDirectory: true)
        }
        return current
    }

    static func buildSwapScript(
        newAppPath: String,
        targetAppPath: String,
        backupAppPath: String,
        ownerUid: uid_t,
        ownerGid: gid_t
    ) -> String {
        let qNew = singleQuote(newAppPath)
        let qTarget = singleQuote(targetAppPath)
        let qBackup = singleQuote(backupAppPath)

        return """
        #!/bin/sh
        set -e
        NEW_APP=\(qNew)
        TARGET_APP=\(qTarget)
        BACKUP_APP=\(qBackup)
        OWNER_UID=\(ownerUid)
        OWNER_GID=\(ownerGid)

        mkdir -p "$(dirname "$TARGET_APP")"

        if [ -e "$TARGET_APP" ]; then
          rm -rf "$BACKUP_APP"
          mv "$TARGET_APP" "$BACKUP_APP"
        fi

        if ! mv "$NEW_APP" "$TARGET_APP" 2>/dev/null; then
          if ! /usr/bin/ditto "$NEW_APP" "$TARGET_APP"; then
            if [ -e "$BACKUP_APP" ]; then
              rm -rf "$TARGET_APP"
              mv "$BACKUP_APP" "$TARGET_APP"
            fi
            exit 1
          fi
        fi

        if [ "$(id -u)" -eq 0 ]; then
          chown -R "$OWNER_UID:$OWNER_GID" "$TARGET_APP" 2>/dev/null || true
        fi

        /usr/bin/xattr -cr "$TARGET_APP" 2>/dev/null || true
        rm -rf "$BACKUP_APP"
        """
    }

    static func buildRelaunchScript(
        oldPid: Int32,
        targetAppPath: String,
        stagingDirPath: String
    ) -> String {
        let qTarget = singleQuote(targetAppPath)
        let qStaging = singleQuote(stagingDirPath)

        return """
        #!/bin/sh
        OLD_PID=\(oldPid)
        TARGET_APP=\(qTarget)
        STAGING_DIR=\(qStaging)

        i=0
        while kill -0 "$OLD_PID" 2>/dev/null && [ "$i" -lt 100 ]; do
          sleep 0.1
          i=$((i + 1))
        done

        /usr/bin/open -n "$TARGET_APP"
        rm -rf "$STAGING_DIR"
        """
    }

    static func performSwapAndScheduleRelaunch(newAppURL: URL, stagingDir: URL) async throws {
        let fm = FileManager.default
        let targetAppURL = try resolveInstallTargetURL()
        let backupAppURL = stagingDir.appendingPathComponent("backup.app", isDirectory: true)
        let swapScriptURL = stagingDir.appendingPathComponent("swap.sh")
        let relaunchScriptURL = stagingDir.appendingPathComponent("relaunch.sh")

        let swapScript = buildSwapScript(
            newAppPath: newAppURL.path,
            targetAppPath: targetAppURL.path,
            backupAppPath: backupAppURL.path,
            ownerUid: getuid(),
            ownerGid: getgid()
        )
        try swapScript.write(to: swapScriptURL, atomically: true, encoding: .utf8)
        try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: swapScriptURL.path)

        let parentDir = targetAppURL.deletingLastPathComponent().path
        let swapRes: (status: Int32, stdout: Data, stderr: Data)
        if fm.isWritableFile(atPath: parentDir) {
            swapRes = try await runProcess("/bin/sh", args: [swapScriptURL.path])
        } else {
            let cmd = "/bin/sh \(singleQuote(swapScriptURL.path))"
            let escapedCmd = cmd.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
            swapRes = try await runProcess("/usr/bin/osascript", args: [
                "-e", "do shell script \"\(escapedCmd)\" with administrator privileges",
            ])
        }

        if swapRes.status != 0 {
            let errText = String(data: swapRes.stderr, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            throw AppUpdaterError.commandFailed(
                errText.isEmpty ? "Não foi possível instalar a atualização em \(targetAppURL.path)." : errText
            )
        }

        let installedExecutable = targetAppURL.appendingPathComponent("Contents/MacOS/uishot")
        guard fm.isExecutableFile(atPath: installedExecutable.path) else {
            throw AppUpdaterError.commandFailed("A atualização não pôde ser confirmada em \(targetAppURL.path).")
        }

        let relaunchScript = buildRelaunchScript(
            oldPid: ProcessInfo.processInfo.processIdentifier,
            targetAppPath: targetAppURL.path,
            stagingDirPath: stagingDir.path
        )
        try relaunchScript.write(to: relaunchScriptURL, atomically: true, encoding: .utf8)
        try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: relaunchScriptURL.path)

        // Executa o reinício sempre na sessão gráfica do usuário atual (nunca como root).
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/bin/sh")
        proc.arguments = ["-c", "/usr/bin/nohup /bin/sh \(singleQuote(relaunchScriptURL.path)) </dev/null >/dev/null 2>&1 &"]
        proc.standardInput = FileHandle.nullDevice
        proc.standardOutput = FileHandle.nullDevice
        proc.standardError = FileHandle.nullDevice
        try proc.run()
        proc.waitUntilExit()
    }
}
