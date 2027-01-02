import CoreGraphics
import Foundation
import XCTest

@testable import UishotApp

final class FlowProjectStoreFilenameTests: TempDirTestCase {
    func testSanitizeFilenameReplacesForbiddenCharactersAndCollapsesSpaces() {
        XCTAssertEqual(FlowProjectStore.sanitizeFilename("Demo: login / fluxo"), "Demo- login - fluxo")
        XCTAssertEqual(FlowProjectStore.sanitizeFilename("   muitos    espaços  "), "muitos espaços")
        XCTAssertEqual(FlowProjectStore.sanitizeFilename("x\ty"), "x-y")
        XCTAssertEqual(FlowProjectStore.sanitizeFilename("..oculto.."), "oculto")
    }

    func testSanitizeFilenameFallbackAndLengthLimit() {
        XCTAssertEqual(FlowProjectStore.sanitizeFilename(""), "Sem nome")
        XCTAssertEqual(FlowProjectStore.sanitizeFilename(" . "), "Sem nome")
        XCTAssertEqual(FlowProjectStore.sanitizeFilename("", fallback: "audio"), "audio")
        XCTAssertEqual(FlowProjectStore.sanitizeFilename(String(repeating: "a", count: 200)).count, 80)
    }

    func testUniqueURLAddsNumericSuffixWhenNameIsTaken() throws {
        let first = FlowProjectStore.uniqueURL(baseName: "Take", in: tempDir)
        XCTAssertEqual(first.lastPathComponent, "Take")
        try FileManager.default.createDirectory(at: first, withIntermediateDirectories: true)

        let second = FlowProjectStore.uniqueURL(baseName: "Take", in: tempDir)
        XCTAssertEqual(second.lastPathComponent, "Take 2")
        try FileManager.default.createDirectory(at: second, withIntermediateDirectories: true)

        XCTAssertEqual(FlowProjectStore.uniqueURL(baseName: "Take", in: tempDir).lastPathComponent, "Take 3")
    }

    func testUniqueURLHandlesExtensionsAndExcludedCurrentItem() throws {
        XCTAssertEqual(FlowProjectStore.uniqueURL(baseName: "clip", extension: ".gif", in: tempDir).lastPathComponent, "clip.gif")

        let existing = tempDir.appendingPathComponent("clip.gif")
        try Data("x".utf8).write(to: existing)
        XCTAssertEqual(FlowProjectStore.uniqueURL(baseName: "clip", extension: "gif", in: tempDir).lastPathComponent, "clip 2.gif")
        XCTAssertEqual(
            FlowProjectStore.uniqueURL(baseName: "clip", extension: "gif", in: tempDir, excluding: existing).lastPathComponent,
            "clip.gif",
            "o próprio item não deve gerar sufixo"
        )
    }

    func testMoveItemSafelySupportsNoOpAndCaseOnlyRename() throws {
        let src = tempDir.appendingPathComponent("abc")
        try Data("x".utf8).write(to: src)

        XCTAssertEqual(try FlowProjectStore.moveItemSafely(from: src, to: src), src)

        let renamed = tempDir.appendingPathComponent("ABC")
        _ = try FlowProjectStore.moveItemSafely(from: src, to: renamed)
        let names = try FileManager.default.contentsOfDirectory(atPath: tempDir.path)
        XCTAssertEqual(names, ["ABC"])
    }
}

final class FlowProjectStoreRoundTripTests: TempDirTestCase {
    private var library: URL { tempDir.appendingPathComponent("library", isDirectory: true) }

    private func makeAudioFile() throws -> URL {
        let url = tempDir.appendingPathComponent("narracao.m4a")
        try Data("audio-bytes".utf8).write(to: url)
        return url
    }

    func testSaveThenLoadPreservesRecordingData() throws {
        let audio = try makeAudioFile()
        let original = TestFixtures.makeSession(name: "Demo: login / fluxo", audioURL: audio)
        var pointer = PointerConfig()
        pointer.style = .circle
        pointer.hexColor = "#0A84FF"
        var webcam = WebcamConfig()
        webcam.showColoredBorder = false

        let saved = try FlowProjectStore.saveNewTake(
            session: original,
            pointerConfig: pointer,
            webcamConfig: webcam,
            exportPreset: .youtube,
            in: library
        )

        XCTAssertEqual(saved.folderURL.lastPathComponent, "Demo- login - fluxo")
        XCTAssertEqual(saved.persistedAudioURL?.lastPathComponent, "Demo- login - fluxo.m4a")
        XCTAssertTrue(FileManager.default.fileExists(atPath: saved.folderURL.appendingPathComponent("project.json").path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: saved.folderURL.appendingPathComponent("frames/f-0000.jpg").path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: saved.folderURL.appendingPathComponent("camera/c-0000.jpg").path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: saved.folderURL.appendingPathComponent("steps/01-inicio.jpg").path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: saved.folderURL.appendingPathComponent("steps/02-entrar.jpg").path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: saved.summary.thumbnailURL.path))

        XCTAssertEqual(saved.summary.stepCount, 2)
        XCTAssertTrue(saved.summary.hasAudio)
        XCTAssertTrue(saved.summary.hasWebcam)
        XCTAssertTrue(saved.summary.hasTranscript)
        XCTAssertEqual(saved.summary.displayHost, "example.com")

        let loaded = try FlowProjectStore.loadTake(from: saved.folderURL)
        let session = loaded.session

        XCTAssertEqual(session.id, original.id)
        XCTAssertEqual(session.name, original.name)
        XCTAssertEqual(session.startedAt, original.startedAt)
        XCTAssertEqual(session.duration, original.duration)
        XCTAssertEqual(session.cssSize, original.cssSize)
        XCTAssertEqual(session.baseUrl, original.baseUrl)
        XCTAssertEqual(session.theme, original.theme)
        XCTAssertEqual(session.presetId, original.presetId)
        XCTAssertEqual(session.pageColors, original.pageColors)
        XCTAssertEqual(session.transcript, original.transcript)
        XCTAssertEqual(session.audioURL?.lastPathComponent, "Demo- login - fluxo.m4a")

        XCTAssertEqual(session.pageFrames.map(\.timestamp), original.pageFrames.map(\.timestamp))
        XCTAssertEqual(session.pageFrames.map(\.jpegData), original.pageFrames.map(\.jpegData))
        XCTAssertEqual(session.cameraFrames.map(\.jpegData), original.cameraFrames.map(\.jpegData))
        XCTAssertEqual(session.cursorSamples.count, original.cursorSamples.count)
        XCTAssertEqual(session.cursorSamples.last?.cssPoint, CGPoint(x: 55, y: 35))
        XCTAssertEqual(session.cursorSamples.last?.isPressed, true)
        XCTAssertEqual(session.clickEvents.first?.cssPoint, CGPoint(x: 30, y: 20))

        XCTAssertEqual(session.steps.map(\.title), ["Início", "Entrar"])
        XCTAssertEqual(session.steps.map(\.kind), [.initial, .click])
        XCTAssertNil(session.steps[0].clickCssPoint)
        XCTAssertEqual(session.steps[1].clickCssPoint, CGPoint(x: 20, y: 10))
        XCTAssertEqual(session.steps[1].selector, "#btn")
        XCTAssertEqual(session.steps.map(\.id), original.steps.map(\.id))
        XCTAssertEqual(session.steps.map(\.jpegData), original.steps.map(\.jpegData))

        XCTAssertEqual(loaded.pointerConfig, pointer)
        XCTAssertEqual(loaded.webcamConfig, webcam)
        XCTAssertEqual(loaded.exportPreset, .youtube)
    }

    func testSavingSameNameTwiceKeepsBothTakes() throws {
        let first = try FlowProjectStore.saveNewTake(
            session: TestFixtures.makeSession(name: "Take"),
            pointerConfig: PointerConfig(),
            webcamConfig: WebcamConfig(),
            exportPreset: .retina,
            in: library
        )
        let second = try FlowProjectStore.saveNewTake(
            session: TestFixtures.makeSession(name: "Take"),
            pointerConfig: PointerConfig(),
            webcamConfig: WebcamConfig(),
            exportPreset: .retina,
            in: library
        )
        XCTAssertEqual(first.folderURL.lastPathComponent, "Take")
        XCTAssertEqual(second.folderURL.lastPathComponent, "Take 2")
    }

    func testListTakesSortsByDateAndSkipsInvalidFolders() throws {
        let older = TestFixtures.makeSession(name: "Antigo", startedAt: Date(timeIntervalSince1970: 1_600_000_000))
        let newer = TestFixtures.makeSession(name: "Novo", startedAt: Date(timeIntervalSince1970: 1_700_000_000))
        for session in [older, newer] {
            _ = try FlowProjectStore.saveNewTake(
                session: session,
                pointerConfig: PointerConfig(),
                webcamConfig: WebcamConfig(),
                exportPreset: .retina,
                in: library
            )
        }

        // Pasta sem manifesto e pasta com manifesto corrompido são ignoradas.
        try FileManager.default.createDirectory(
            at: library.appendingPathComponent("vazia"),
            withIntermediateDirectories: true
        )
        let broken = library.appendingPathComponent("quebrada")
        try FileManager.default.createDirectory(at: broken, withIntermediateDirectories: true)
        try Data("{ não é json".utf8).write(to: broken.appendingPathComponent("project.json"))

        XCTAssertEqual(FlowProjectStore.listTakes(in: library).map(\.name), ["Novo", "Antigo"])
        XCTAssertTrue(FlowProjectStore.listTakes(in: tempDir.appendingPathComponent("nao-existe")).isEmpty)
    }

    func testLoadTakeReportsMissingAndCorruptedManifests() throws {
        let empty = tempDir.appendingPathComponent("sem-manifesto")
        try FileManager.default.createDirectory(at: empty, withIntermediateDirectories: true)
        XCTAssertThrowsError(try FlowProjectStore.loadTake(from: empty)) { error in
            XCTAssertEqual(error as? FlowProjectStoreError, .missingManifest)
        }

        let broken = tempDir.appendingPathComponent("corrompido")
        try FileManager.default.createDirectory(at: broken, withIntermediateDirectories: true)
        try Data("{}".utf8).write(to: broken.appendingPathComponent("project.json"))
        XCTAssertThrowsError(try FlowProjectStore.loadTake(from: broken))
    }

    func testRenameTakeMovesFolderAndAudioAndIgnoresBlankNames() throws {
        let audio = try makeAudioFile()
        let saved = try FlowProjectStore.saveNewTake(
            session: TestFixtures.makeSession(name: "Original", audioURL: audio),
            pointerConfig: PointerConfig(),
            webcamConfig: WebcamConfig(),
            exportPreset: .retina,
            in: library
        )

        let unchanged = try FlowProjectStore.renameTake(folderURL: saved.folderURL, newName: "   ")
        XCTAssertEqual(unchanged.newFolderURL, saved.folderURL)
        XCTAssertEqual(unchanged.summary.name, "Original")

        let renamed = try FlowProjectStore.renameTake(folderURL: saved.folderURL, newName: "Novo nome")
        XCTAssertEqual(renamed.newFolderURL.lastPathComponent, "Novo nome")
        XCTAssertEqual(renamed.newAudioURL?.lastPathComponent, "Novo nome.m4a")
        XCTAssertFalse(FileManager.default.fileExists(atPath: saved.folderURL.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: renamed.newAudioURL?.path ?? ""))

        let loaded = try FlowProjectStore.loadTake(from: renamed.newFolderURL)
        XCTAssertEqual(loaded.session.name, "Novo nome")
        XCTAssertEqual(loaded.session.audioURL?.lastPathComponent, "Novo nome.m4a")
    }

    func testUpdateTakeMetadataRewritesStepsAndRemovesOrphanFiles() throws {
        let saved = try FlowProjectStore.saveNewTake(
            session: TestFixtures.makeSession(name: "Editável"),
            pointerConfig: PointerConfig(),
            webcamConfig: WebcamConfig(),
            exportPreset: .retina,
            in: library
        )
        let loaded = try FlowProjectStore.loadTake(from: saved.folderURL)
        var remaining = loaded.session.steps[1]
        remaining.title = "Concluir compra"

        var pointer = PointerConfig()
        pointer.style = .hidden
        let transcript = [TranscriptSegment(startTime: 0, endTime: 1, text: "Editado")]

        let updated = try FlowProjectStore.updateTakeMetadata(
            folderURL: saved.folderURL,
            name: "Renomeado",
            steps: [remaining],
            transcript: transcript,
            pointerConfig: pointer,
            webcamConfig: WebcamConfig(),
            exportPreset: .ultra
        )

        XCTAssertEqual(updated.newFolderURL.lastPathComponent, "Renomeado")
        let stepFiles = try FileManager.default
            .contentsOfDirectory(atPath: updated.newFolderURL.appendingPathComponent("steps").path)
        XCTAssertEqual(stepFiles, ["01-concluir-compra.jpg"])

        let reloaded = try FlowProjectStore.loadTake(from: updated.newFolderURL)
        XCTAssertEqual(reloaded.session.name, "Renomeado")
        XCTAssertEqual(reloaded.session.steps.map(\.title), ["Concluir compra"])
        XCTAssertEqual(reloaded.session.transcript, transcript)
        XCTAssertEqual(reloaded.pointerConfig.style, .hidden)
        XCTAssertEqual(reloaded.exportPreset, .ultra)

        XCTAssertThrowsError(
            try FlowProjectStore.updateTakeMetadata(
                folderURL: tempDir.appendingPathComponent("inexistente"),
                name: "x",
                steps: [],
                transcript: [],
                pointerConfig: PointerConfig(),
                webcamConfig: WebcamConfig(),
                exportPreset: .retina
            )
        ) { error in
            XCTAssertEqual(error as? FlowProjectStoreError, .missingManifest)
        }
    }

    func testDeleteTakeIgnoresMissingFolder() {
        XCTAssertNoThrow(try FlowProjectStore.deleteTake(at: tempDir.appendingPathComponent("nao-existe")))
    }
}

final class StudioSessionStoreTests: TempDirTestCase {
    func testCreateListAndRenameSessionWithNestedTake() throws {
        let library = tempDir.appendingPathComponent("sessoes", isDirectory: true)
        let created = try StudioSessionStore.createSession(name: "Landing page", baseUrl: "https://example.com", in: library)

        for sub in ["shots", "takes", "exports"] {
            var isDir: ObjCBool = false
            XCTAssertTrue(FileManager.default.fileExists(atPath: created.folderURL.appendingPathComponent(sub).path, isDirectory: &isDir))
            XCTAssertTrue(isDir.boolValue)
        }

        _ = try FlowProjectStore.saveNewTake(
            session: TestFixtures.makeSession(name: "Take 1"),
            pointerConfig: PointerConfig(),
            webcamConfig: WebcamConfig(),
            exportPreset: .retina,
            in: created.folderURL.appendingPathComponent("takes", isDirectory: true)
        )

        let listed = StudioSessionStore.listSessions(in: library)
        XCTAssertEqual(listed.count, 1)
        XCTAssertEqual(listed[0].id, created.id)
        XCTAssertEqual(listed[0].name, "Landing page")
        XCTAssertEqual(listed[0].baseUrl, "https://example.com")
        XCTAssertEqual(listed[0].takes.map(\.name), ["Take 1"])
        XCTAssertEqual(listed[0].totalItemsCount, 1)

        let renamed = try StudioSessionStore.renameSession(listed[0], newName: "Home nova")
        XCTAssertEqual(renamed.name, "Home nova")
        XCTAssertEqual(renamed.folderURL.lastPathComponent, "Home nova")

        let relisted = StudioSessionStore.listSessions(in: library)
        XCTAssertEqual(relisted.map(\.name), ["Home nova"])
        XCTAssertEqual(relisted.first?.takes.map(\.name), ["Take 1"])
    }

    func testExportedMediaFormattedSize() {
        func media(bytes: UInt64) -> StudioExportedMedia {
            StudioExportedMedia(
                id: UUID(),
                createdAt: TestFixtures.fixedDate,
                name: "clip",
                kind: .gif,
                filename: "clip.gif",
                filePath: "/tmp/clip.gif",
                thumbnailPath: "/tmp/clip.jpg",
                duration: 1,
                bytesLen: bytes,
                sourceTakeId: nil
            )
        }
        XCTAssertEqual(media(bytes: 2 * 1024 * 1024).formattedSize, "2.0 MB")
        XCTAssertEqual(media(bytes: 10 * 1024).formattedSize, "10 KB")
        XCTAssertEqual(media(bytes: 10).formattedSize, "1 KB")
    }
}
