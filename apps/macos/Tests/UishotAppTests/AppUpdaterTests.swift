import CryptoKit
import Foundation
import XCTest

@testable import UishotApp

final class AppUpdaterVersionTests: XCTestCase {
    func testNormalizeVersionStripsLeadingV() {
        XCTAssertEqual(AppUpdater.normalizeVersion("v0.3.0"), "0.3.0")
        XCTAssertEqual(AppUpdater.normalizeVersion("V1.2"), "1.2")
        XCTAssertEqual(AppUpdater.normalizeVersion("  0.3.0 \n"), "0.3.0")
    }

    func testVersionComparisonIsNumericNotLexicographic() {
        XCTAssertTrue(AppUpdater.isNewerVersion("v0.10.0", than: "0.9.0"))
        XCTAssertTrue(AppUpdater.isNewerVersion("0.3.1", than: "0.3.0"))
        XCTAssertTrue(AppUpdater.isNewerVersion("1.0.0", than: "0.99.99"))
        XCTAssertFalse(AppUpdater.isNewerVersion("0.3.0", than: "0.3.0"))
        XCTAssertFalse(AppUpdater.isNewerVersion("0.2.7", than: "0.3.0"))
    }

    func testVersionComparisonTreatsMissingComponentsAsZeroAndIgnoresSuffix() {
        XCTAssertFalse(AppUpdater.isNewerVersion("1.0", than: "1.0.0"))
        XCTAssertFalse(AppUpdater.isNewerVersion("1.0.0", than: "1.0"))
        XCTAssertTrue(AppUpdater.isNewerVersion("1.0.1", than: "1.0"))
        XCTAssertFalse(AppUpdater.isNewerVersion("0.3.0-beta", than: "0.3.0"))
    }

    func testExpectedAssetSuffixTargetsMacZipArchive() {
        XCTAssertTrue(AppUpdater.expectedAssetSuffix.hasPrefix("-macos-"))
        XCTAssertTrue(AppUpdater.expectedAssetSuffix.hasSuffix(".zip"))
    }
}

final class AppUpdaterChecksumTests: TempDirTestCase {
    private let zipHash = "5c06fbc7df666208bc482fc0220a4abf4603cc7caa250997a0c07ae4d1f30fd3"
    private let dmgHash = "70d22b06b6c03c3d28c0f1b196c8fe565109c9cbbcab765ea24dd8d254d6463a"
    private let cliHash = "5a083d2ea50533a2e057316f0d39fffa908b4f1638101c1ad176cf01a300f00d"

    private var sums: String {
        """
        \(dmgHash)  uishot-v0.3.0-macos-arm64.dmg
        \(zipHash)  uishot-v0.3.0-macos-arm64.zip
        \(cliHash)  uishot-cli-v0.3.0-macos-arm64.tar.gz
        """
    }

    func testParseSha256SumsFindsExactAssetOnly() {
        XCTAssertEqual(AppUpdater.parseSha256Sums(text: sums, assetName: "uishot-v0.3.0-macos-arm64.zip"), zipHash)
        XCTAssertEqual(AppUpdater.parseSha256Sums(text: sums, assetName: "uishot-v0.3.0-macos-arm64.dmg"), dmgHash)
        XCTAssertNil(AppUpdater.parseSha256Sums(text: sums, assetName: "uishot-v9.9.9-macos-arm64.zip"))
        XCTAssertNil(AppUpdater.parseSha256Sums(text: sums, assetName: "macos-arm64.zip"), "não pode casar por sufixo parcial do nome")
    }

    func testParseSha256SumsAcceptsBinaryMarkerUppercaseAndCRLF() {
        let text = "\(zipHash.uppercased()) *uishot-v0.3.0-macos-arm64.zip\r\n\(dmgHash)  dist/uishot-v0.3.0-macos-arm64.dmg\r\n"
        XCTAssertEqual(AppUpdater.parseSha256Sums(text: text, assetName: "uishot-v0.3.0-macos-arm64.zip"), zipHash)
        XCTAssertEqual(AppUpdater.parseSha256Sums(text: text, assetName: "uishot-v0.3.0-macos-arm64.dmg"), dmgHash)
    }

    func testParseSha256SumsRejectsMalformedHashes() {
        XCTAssertNil(AppUpdater.parseSha256Sums(text: "abc123  uishot.zip", assetName: "uishot.zip"))
        XCTAssertNil(AppUpdater.parseSha256Sums(text: "", assetName: "uishot.zip"))
        XCTAssertNil(AppUpdater.parseSha256Sums(text: "somente-uma-coluna", assetName: "uishot.zip"))
    }

    func testComputeFileSha256MatchesKnownVectors() throws {
        let abc = tempDir.appendingPathComponent("abc.bin")
        try Data("abc".utf8).write(to: abc)
        XCTAssertEqual(
            try AppUpdater.computeFileSha256(at: abc),
            "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad"
        )

        let empty = tempDir.appendingPathComponent("empty.bin")
        try Data().write(to: empty)
        XCTAssertEqual(
            try AppUpdater.computeFileSha256(at: empty),
            "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855"
        )
    }

    func testComputeFileSha256HandlesFilesLargerThanReadChunk() throws {
        var bytes = Data(count: 3 * 1024 * 1024 + 123)
        for i in stride(from: 0, to: bytes.count, by: 997) {
            bytes[i] = UInt8(truncatingIfNeeded: i)
        }
        let url = tempDir.appendingPathComponent("big.bin")
        try bytes.write(to: url)

        let expected = SHA256.hash(data: bytes).map { String(format: "%02x", $0) }.joined()
        XCTAssertEqual(try AppUpdater.computeFileSha256(at: url), expected)
    }

    func testComputeFileSha256FailsForMissingFile() {
        XCTAssertThrowsError(try AppUpdater.computeFileSha256(at: tempDir.appendingPathComponent("nao-existe")))
    }
}

/// O atualizador troca o app em disco com um script `sh`; estes testes executam o script de verdade
/// em diretórios temporários, inclusive com aspas simples no caminho.
final class AppUpdaterScriptTests: TempDirTestCase {
    private func makeApp(at url: URL, marker: String) throws {
        try FileManager.default.createDirectory(at: url.appendingPathComponent("Contents"), withIntermediateDirectories: true)
        try Data(marker.utf8).write(to: url.appendingPathComponent("Contents/marker.txt"))
    }

    private func marker(of app: URL) throws -> String {
        try String(contentsOf: app.appendingPathComponent("Contents/marker.txt"), encoding: .utf8)
    }

    private func swapScript(new: URL, target: URL, backup: URL) -> String {
        AppUpdater.buildSwapScript(
            newAppPath: new.path,
            targetAppPath: target.path,
            backupAppPath: backup.path,
            ownerUid: getuid(),
            ownerGid: getgid()
        )
    }

    func testSwapReplacesExistingAppAndCleansUpBackup() throws {
        let base = tempDir.appendingPathComponent("it's a dir", isDirectory: true)
        let newApp = base.appendingPathComponent("staging/uishot.app")
        let target = base.appendingPathComponent("Applications/uishot.app")
        let backup = base.appendingPathComponent("Applications/uishot.app.bak")
        try makeApp(at: newApp, marker: "novo")
        try makeApp(at: target, marker: "antigo")

        let status = try runShellScript(swapScript(new: newApp, target: target, backup: backup), in: tempDir)

        XCTAssertEqual(status, 0)
        XCTAssertEqual(try marker(of: target), "novo")
        XCTAssertFalse(FileManager.default.fileExists(atPath: backup.path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: newApp.path))
    }

    func testSwapInstallsFreshWhenNoPreviousAppExists() throws {
        let newApp = tempDir.appendingPathComponent("staging/uishot.app")
        let target = tempDir.appendingPathComponent("novo-destino/uishot.app")
        try makeApp(at: newApp, marker: "novo")

        let status = try runShellScript(
            swapScript(new: newApp, target: target, backup: tempDir.appendingPathComponent("uishot.bak")),
            in: tempDir
        )

        XCTAssertEqual(status, 0)
        XCTAssertEqual(try marker(of: target), "novo")
    }

    func testSwapRollsBackWhenNewAppIsMissing() throws {
        let target = tempDir.appendingPathComponent("Applications/uishot.app")
        let backup = tempDir.appendingPathComponent("Applications/uishot.app.bak")
        try makeApp(at: target, marker: "antigo")

        let status = try runShellScript(
            swapScript(new: tempDir.appendingPathComponent("nao-existe.app"), target: target, backup: backup),
            in: tempDir
        )

        XCTAssertNotEqual(status, 0)
        XCTAssertEqual(try marker(of: target), "antigo", "a versão anterior deve ser restaurada")
    }

    func testGeneratedScriptsAreSyntacticallyValidAndQuotePaths() throws {
        let swap = AppUpdater.buildSwapScript(
            newAppPath: "/tmp/it's new.app",
            targetAppPath: "/Applications/uishot.app",
            backupAppPath: "/tmp/backup.app",
            ownerUid: 501,
            ownerGid: 20
        )
        let relaunch = AppUpdater.buildRelaunchScript(
            oldPid: 4242,
            targetAppPath: "/Applications/it's here/uishot.app",
            stagingDirPath: "/tmp/staging dir"
        )

        XCTAssertTrue(swap.contains("NEW_APP='/tmp/it'\\''s new.app'"))
        XCTAssertTrue(swap.contains("OWNER_UID=501"))
        XCTAssertTrue(relaunch.contains("OLD_PID=4242"))
        XCTAssertTrue(relaunch.contains("TARGET_APP='/Applications/it'\\''s here/uishot.app'"))
        XCTAssertTrue(relaunch.contains("STAGING_DIR='/tmp/staging dir'"))

        for script in [swap, relaunch] {
            let file = tempDir.appendingPathComponent("syntax-\(UUID().uuidString).sh")
            try script.write(to: file, atomically: true, encoding: .utf8)
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/bin/sh")
            process.arguments = ["-n", file.path]
            try process.run()
            process.waitUntilExit()
            XCTAssertEqual(process.terminationStatus, 0)
        }
    }
}
