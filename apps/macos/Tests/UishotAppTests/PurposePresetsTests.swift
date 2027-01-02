import Foundation
import XCTest

@testable import UishotApp

final class PurposePresetsTests: TempDirTestCase {
    private var storageURL: URL {
        tempDir.appendingPathComponent("purpose-presets.json")
    }

    func testBuiltInPresetsAreValidAndUnique() {
        let builtIn = PurposePreset.builtIn
        XCTAssertEqual(builtIn.count, 4)

        let ids = Set(builtIn.map(\.id))
        XCTAssertEqual(ids.count, 4)
        XCTAssertEqual(ids, ["documentacao", "revisao-pr", "hero-landing", "redes-sociais"])

        for preset in builtIn {
            XCTAssertTrue(preset.isBuiltIn)
            XCTAssertFalse(preset.name.isEmpty)
            XCTAssertFalse(preset.description.isEmpty)
            XCTAssertEqual(preset.config, preset.config.normalized(), "\(preset.id) já deve estar normalizado")
            XCTAssertFalse(preset.summaryText.isEmpty)
        }
    }

    func testStoreCreateLoadRenameAndDeleteCustomPreset() throws {
        XCTAssertTrue(PurposePresetStore.loadCustomPresets(from: storageURL).isEmpty)

        let config = PurposePresetConfig(
            presetIds: ["desktop-app", "web-hero"],
            includeWindow: true,
            themes: ["dark"],
            scale: 3,
            fullPage: true,
            format: "png",
            optimizePng: true,
            recordingQualityRaw: RecordingQuality.ultra.rawValue,
            videoExportProfile: .youtube
        )

        let created = try PurposePresetStore.createCustomPreset(
            name: "  Sprint Review  ",
            description: "Capturas semanais",
            config: config,
            in: storageURL
        )
        XCTAssertFalse(created.preset.isBuiltIn)
        XCTAssertEqual(created.preset.name, "Sprint Review")
        XCTAssertEqual(created.customPresets.count, 1)

        let loaded = PurposePresetStore.loadCustomPresets(from: storageURL)
        XCTAssertEqual(loaded, [created.preset])
        XCTAssertEqual(PurposePresetStore.allPresets(custom: loaded).count, 5)

        let renamed = try PurposePresetStore.renameCustomPreset(
            id: created.preset.id,
            newName: "Demo Executiva",
            in: storageURL
        )
        XCTAssertEqual(renamed.first?.name, "Demo Executiva")
        XCTAssertEqual(PurposePresetStore.loadCustomPresets(from: storageURL).first?.name, "Demo Executiva")

        let remaining = try PurposePresetStore.deleteCustomPreset(id: created.preset.id, in: storageURL)
        XCTAssertTrue(remaining.isEmpty)
        XCTAssertTrue(PurposePresetStore.loadCustomPresets(from: storageURL).isEmpty)
    }

    func testStoreValidationAndBuiltInProtection() {
        let cfg = PurposePresetConfig(presetIds: ["desktop-app"])

        XCTAssertThrowsError(
            try PurposePresetStore.createCustomPreset(name: "   ", config: cfg, in: storageURL)
        ) { error in
            XCTAssertEqual(error as? PurposePresetStoreError, .emptyName)
        }

        XCTAssertThrowsError(
            try PurposePresetStore.renameCustomPreset(id: "documentacao", newName: "Outro", in: storageURL)
        ) { error in
            XCTAssertEqual(error as? PurposePresetStoreError, .cannotModifyBuiltIn)
        }

        XCTAssertThrowsError(
            try PurposePresetStore.deleteCustomPreset(id: "revisao-pr", in: storageURL)
        ) { error in
            XCTAssertEqual(error as? PurposePresetStoreError, .cannotModifyBuiltIn)
        }

        XCTAssertThrowsError(
            try PurposePresetStore.deleteCustomPreset(id: "custom-inexistente", in: storageURL)
        ) { error in
            XCTAssertEqual(error as? PurposePresetStoreError, .presetNotFound)
        }
    }

    func testStoreHandlesCorruptedFileGracefully() throws {
        try Data("{ inválido".utf8).write(to: storageURL)
        XCTAssertTrue(PurposePresetStore.loadCustomPresets(from: storageURL).isEmpty)
    }

    func testConfigNormalizationAndSemanticMatching() {
        let messy = PurposePresetConfig(
            presetIds: ["unknown", "desktop-app", "desktop-app"],
            includeWindow: false,
            customEnabled: false,
            themes: ["invalido"],
            scale: 99,
            fullPage: false,
            format: "WEBP",
            optimizePng: true,
            recordingQualityRaw: "desconhecido",
            videoExportProfile: .social
        )
        let norm = messy.normalized(availablePresetIds: ["desktop-app", "mobile-app"])
        XCTAssertEqual(norm.presetIds, ["desktop-app"])
        XCTAssertEqual(norm.themes, ["light", "dark"])
        XCTAssertEqual(norm.scale, 3)
        XCTAssertEqual(norm.format, "webp")
        XCTAssertFalse(norm.optimizePng, "WebP não usa otimização PNG")
        XCTAssertEqual(norm.recordingQuality, .high)

        let emptyDevices = PurposePresetConfig(presetIds: [], includeWindow: false, customEnabled: false).normalized()
        XCTAssertTrue(emptyDevices.includeWindow, "sem dispositivos ativos, ativa janela como fallback")

        let a = PurposePresetConfig(presetIds: ["desktop-app", "mobile-app"], customWidth: 1000, themes: ["dark", "light"])
        let b = PurposePresetConfig(presetIds: ["mobile-app", "desktop-app"], customWidth: 2000, themes: ["light", "dark"])
        XCTAssertTrue(a.semanticallyMatches(b), "ordem e customWidth (quando custom desativado) não alteram equivalência")
    }

    func testApplyPresetUpdatesStateAndMatchesActivePreset() {
        var state = PurposePresetApplicationState()
        let prPreset = PurposePreset.builtIn.first { $0.id == "revisao-pr" }!

        state.apply(prPreset, availablePresetIds: ["desktop-app", "mobile-app", "tablet-app"])
        XCTAssertEqual(state.selectedPresetIds, ["desktop-app", "mobile-app"])
        XCTAssertFalse(state.windowDeviceEnabled)
        XCTAssertFalse(state.customEnabled)
        XCTAssertEqual(state.selectedThemes, ["light", "dark"])
        XCTAssertEqual(state.scale, 1)
        XCTAssertFalse(state.fullPage)
        XCTAssertEqual(state.format, "webp")
        XCTAssertFalse(state.optimizePng)
        XCTAssertEqual(state.recordingQuality, .web)
        XCTAssertEqual(state.videoExportProfile, .social)

        let matched = PurposePresetStore.matchingPreset(for: state.toPresetConfig(), in: PurposePreset.builtIn)
        XCTAssertEqual(matched?.id, "revisao-pr")

        state.scale = 3
        XCTAssertNil(PurposePresetStore.matchingPreset(for: state.toPresetConfig(), in: PurposePreset.builtIn))
    }

    func testSnakeCaseJSONEncodingMatchesTomlSchema() throws {
        let doc = PurposePreset.builtIn.first { $0.id == "documentacao" }!
        let data = try JSONEncoder().encode(doc.config)
        let json = try XCTUnwrap(String(data: data, encoding: .utf8))
        XCTAssertTrue(json.contains("\"preset_ids\""))
        XCTAssertTrue(json.contains("\"include_window\""))
        XCTAssertTrue(json.contains("\"full_page\""))
        XCTAssertTrue(json.contains("\"optimize_png\""))
        XCTAssertTrue(json.contains("\"video_export_profile\""))
    }
}
