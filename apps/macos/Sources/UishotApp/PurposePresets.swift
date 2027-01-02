import Foundation

/// Configuração completa de captura e vídeo bundled em um preset por finalidade.
/// As chaves JSON em `snake_case` são alinhadas ao futuro esquema `uishot.toml`.
struct PurposePresetConfig: Equatable, Codable, Sendable {
    var presetIds: [String]
    var includeWindow: Bool
    var customEnabled: Bool
    var customRatioRaw: String
    var customWidth: Int
    var customHeight: Int
    var themes: [String]
    var scale: UInt8
    var fullPage: Bool
    var format: String
    var optimizePng: Bool
    var recordingQualityRaw: String
    var videoExportProfile: FlowExportPreset

    enum CodingKeys: String, CodingKey {
        case presetIds = "preset_ids"
        case includeWindow = "include_window"
        case customEnabled = "custom_enabled"
        case customRatioRaw = "custom_ratio"
        case customWidth = "custom_width"
        case customHeight = "custom_height"
        case themes
        case scale
        case fullPage = "full_page"
        case format
        case optimizePng = "optimize_png"
        case recordingQualityRaw = "recording_quality"
        case videoExportProfile = "video_export_profile"
    }

    init(
        presetIds: [String],
        includeWindow: Bool = false,
        customEnabled: Bool = false,
        customRatioRaw: String = AspectRatioPreset.r16x9.rawValue,
        customWidth: Int = 2560,
        customHeight: Int = 1440,
        themes: [String] = ["light", "dark"],
        scale: UInt8 = 2,
        fullPage: Bool = false,
        format: String = "png",
        optimizePng: Bool = false,
        recordingQualityRaw: String = RecordingQuality.high.rawValue,
        videoExportProfile: FlowExportPreset = .retina
    ) {
        self.presetIds = presetIds
        self.includeWindow = includeWindow
        self.customEnabled = customEnabled
        self.customRatioRaw = customRatioRaw
        self.customWidth = customWidth
        self.customHeight = customHeight
        self.themes = themes
        self.scale = scale
        self.fullPage = fullPage
        self.format = format
        self.optimizePng = optimizePng
        self.recordingQualityRaw = recordingQualityRaw
        self.videoExportProfile = videoExportProfile
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.presetIds = (try? c.decode([String].self, forKey: .presetIds)) ?? []
        self.includeWindow = (try? c.decode(Bool.self, forKey: .includeWindow)) ?? false
        self.customEnabled = (try? c.decode(Bool.self, forKey: .customEnabled)) ?? false
        self.customRatioRaw = (try? c.decode(String.self, forKey: .customRatioRaw)) ?? AspectRatioPreset.r16x9.rawValue
        self.customWidth = (try? c.decode(Int.self, forKey: .customWidth)) ?? 2560
        self.customHeight = (try? c.decode(Int.self, forKey: .customHeight)) ?? 1440
        self.themes = (try? c.decode([String].self, forKey: .themes)) ?? ["light", "dark"]
        self.scale = (try? c.decode(UInt8.self, forKey: .scale)) ?? 2
        self.fullPage = (try? c.decode(Bool.self, forKey: .fullPage)) ?? false
        self.format = (try? c.decode(String.self, forKey: .format)) ?? "png"
        self.optimizePng = (try? c.decode(Bool.self, forKey: .optimizePng)) ?? false
        self.recordingQualityRaw = (try? c.decode(String.self, forKey: .recordingQualityRaw)) ?? RecordingQuality.high.rawValue
        self.videoExportProfile = (try? c.decode(FlowExportPreset.self, forKey: .videoExportProfile)) ?? .retina
    }

    nonisolated func normalized(availablePresetIds: Set<String>? = nil) -> PurposePresetConfig {
        let cleanedIds = presetIds
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { id in
                guard !id.isEmpty else { return false }
                if let availablePresetIds {
                    return availablePresetIds.contains(id)
                }
                return true
            }
        var uniqueIds: [String] = []
        for id in cleanedIds where !uniqueIds.contains(id) {
            uniqueIds.append(id)
        }

        var includeWin = includeWindow
        let useCustom = customEnabled
        if uniqueIds.isEmpty && !includeWin && !useCustom {
            includeWin = true
        }

        let validThemes = ["light", "dark"]
        var uniqueThemes: [String] = []
        for theme in themes {
            let norm = theme.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            if validThemes.contains(norm) && !uniqueThemes.contains(norm) {
                uniqueThemes.append(norm)
            }
        }
        if uniqueThemes.isEmpty {
            uniqueThemes = ["light", "dark"]
        }

        let clampedScale = max(1, min(3, scale))
        let normFormat = format.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == "webp" ? "webp" : "png"
        let normOptimize = (normFormat == "png") ? optimizePng : false
        let normRatio = AspectRatioPreset(rawValue: customRatioRaw)?.rawValue ?? AspectRatioPreset.free.rawValue
        let clampedW = max(240, min(7680, customWidth))
        let clampedH = max(240, min(7680, customHeight))
        let normQuality = RecordingQuality(rawValue: recordingQualityRaw)?.rawValue ?? RecordingQuality.high.rawValue

        return PurposePresetConfig(
            presetIds: uniqueIds,
            includeWindow: includeWin,
            customEnabled: useCustom,
            customRatioRaw: normRatio,
            customWidth: clampedW,
            customHeight: clampedH,
            themes: uniqueThemes,
            scale: clampedScale,
            fullPage: fullPage,
            format: normFormat,
            optimizePng: normOptimize,
            recordingQualityRaw: normQuality,
            videoExportProfile: videoExportProfile
        )
    }

    nonisolated func semanticallyMatches(_ other: PurposePresetConfig) -> Bool {
        let a = normalized()
        let b = other.normalized()
        guard Set(a.presetIds) == Set(b.presetIds),
              a.includeWindow == b.includeWindow,
              a.customEnabled == b.customEnabled,
              Set(a.themes) == Set(b.themes),
              a.scale == b.scale,
              a.fullPage == b.fullPage,
              a.format == b.format,
              a.recordingQualityRaw == b.recordingQualityRaw,
              a.videoExportProfile == b.videoExportProfile else {
            return false
        }
        if a.format == "png" && a.optimizePng != b.optimizePng {
            return false
        }
        if a.customEnabled {
            guard a.customRatioRaw == b.customRatioRaw,
                  a.customWidth == b.customWidth,
                  a.customHeight == b.customHeight else {
                return false
            }
        }
        return true
    }

    var recordingQuality: RecordingQuality {
        RecordingQuality(rawValue: recordingQualityRaw) ?? .high
    }

    var customRatio: AspectRatioPreset {
        AspectRatioPreset(rawValue: customRatioRaw) ?? .free
    }
}

struct PurposePreset: Identifiable, Equatable, Codable, Sendable {
    let id: String
    var name: String
    var description: String
    var iconName: String
    let isBuiltIn: Bool
    var config: PurposePresetConfig

    var summaryText: String {
        var parts: [String] = ["\(config.scale)x"]
        if config.fullPage {
            parts.append("Página inteira")
        }
        parts.append(config.format.uppercased())
        parts.append(config.videoExportProfile.label)
        return parts.joined(separator: " · ")
    }

    /// Presets integrados espelhando `default_purpose_presets()` no core Rust.
    static let builtIn: [PurposePreset] = [
        PurposePreset(
            id: "documentacao",
            name: "Documentação",
            description: "Desktop e janela em página inteira, PNG otimizado 2× em claro e escuro.",
            iconName: "doc.text.image",
            isBuiltIn: true,
            config: PurposePresetConfig(
                presetIds: ["desktop-app"],
                includeWindow: true,
                themes: ["light", "dark"],
                scale: 2,
                fullPage: true,
                format: "png",
                optimizePng: true,
                recordingQualityRaw: RecordingQuality.high.rawValue,
                videoExportProfile: .web
            )
        ),
        PurposePreset(
            id: "revisao-pr",
            name: "Revisão de PR",
            description: "Desktop e mobile leves em WebP 1× para anexar rápido em pull requests.",
            iconName: "arrow.triangle.pull",
            isBuiltIn: true,
            config: PurposePresetConfig(
                presetIds: ["desktop-app", "mobile-app"],
                includeWindow: false,
                themes: ["light", "dark"],
                scale: 1,
                fullPage: false,
                format: "webp",
                optimizePng: false,
                recordingQualityRaw: RecordingQuality.web.rawValue,
                videoExportProfile: .social
            )
        ),
        PurposePreset(
            id: "hero-landing",
            name: "Hero de landing page",
            description: "Web hero e banner wide em 2× Retina nos temas claro e escuro.",
            iconName: "sparkles.rectangle.stack",
            isBuiltIn: true,
            config: PurposePresetConfig(
                presetIds: ["web-hero", "web-wide"],
                includeWindow: false,
                themes: ["light", "dark"],
                scale: 2,
                fullPage: false,
                format: "png",
                optimizePng: false,
                recordingQualityRaw: RecordingQuality.ultra.rawValue,
                videoExportProfile: .retina
            )
        ),
        PurposePreset(
            id: "redes-sociais",
            name: "Redes sociais",
            description: "Instagram 4:5, Stories/Reels e LinkedIn em 2× no tema escuro.",
            iconName: "megaphone",
            isBuiltIn: true,
            config: PurposePresetConfig(
                presetIds: ["ig-portrait", "ig-story", "linkedin-landscape"],
                includeWindow: false,
                themes: ["dark"],
                scale: 2,
                fullPage: false,
                format: "png",
                optimizePng: false,
                recordingQualityRaw: RecordingQuality.high.rawValue,
                videoExportProfile: .social
            )
        ),
    ]
}

enum PurposePresetStoreError: LocalizedError, Equatable {
    case emptyName
    case cannotModifyBuiltIn
    case presetNotFound

    var errorDescription: String? {
        switch self {
        case .emptyName:
            return "Informe um nome para o preset."
        case .cannotModifyBuiltIn:
            return "Presets integrados não podem ser renomeados ou excluídos."
        case .presetNotFound:
            return "Preset personalizado não encontrado."
        }
    }
}

private struct PurposePresetEnvelope: Codable, Sendable {
    var schemaVersion: Int = 1
    var presets: [PurposePreset]
}

enum PurposePresetStore {
    nonisolated static var defaultStorageURL: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser
                .appendingPathComponent("Library/Application Support", isDirectory: true)
        return base
            .appendingPathComponent("uishot", isDirectory: true)
            .appendingPathComponent("purpose-presets.json")
    }

    nonisolated static func loadCustomPresets(from fileURL: URL = defaultStorageURL) -> [PurposePreset] {
        guard FileManager.default.fileExists(atPath: fileURL.path),
              let data = try? Data(contentsOf: fileURL) else {
            return []
        }
        let decoder = JSONDecoder()
        if let envelope = try? decoder.decode(PurposePresetEnvelope.self, from: data) {
            return envelope.presets.filter { !$0.isBuiltIn }
        }
        if let legacyArray = try? decoder.decode([PurposePreset].self, from: data) {
            return legacyArray.filter { !$0.isBuiltIn }
        }
        return []
    }

    nonisolated static func saveCustomPresets(_ presets: [PurposePreset], to fileURL: URL = defaultStorageURL) throws {
        let fm = FileManager.default
        let dir = fileURL.deletingLastPathComponent()
        try fm.createDirectory(at: dir, withIntermediateDirectories: true)

        let customOnly = presets.filter { !$0.isBuiltIn }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let payload = PurposePresetEnvelope(schemaVersion: 1, presets: customOnly)
        let data = try encoder.encode(payload)
        try data.write(to: fileURL, options: .atomic)
    }

    nonisolated static func allPresets(custom: [PurposePreset]) -> [PurposePreset] {
        PurposePreset.builtIn + custom.filter { !$0.isBuiltIn }
    }

    nonisolated static func createCustomPreset(
        name: String,
        description: String = "",
        config: PurposePresetConfig,
        in fileURL: URL = defaultStorageURL
    ) throws -> (preset: PurposePreset, customPresets: [PurposePreset]) {
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedName.isEmpty else {
            throw PurposePresetStoreError.emptyName
        }

        let trimmedDesc = description.trimmingCharacters(in: .whitespacesAndNewlines)
        let slug = FlowExporter.slugify(trimmedName)
        let suffix = String(UUID().uuidString.prefix(6)).lowercased()
        let preset = PurposePreset(
            id: "custom-\(slug)-\(suffix)",
            name: trimmedName,
            description: trimmedDesc.isEmpty ? "Preset personalizado salvo localmente." : trimmedDesc,
            iconName: "bookmark.fill",
            isBuiltIn: false,
            config: config.normalized()
        )

        var current = loadCustomPresets(from: fileURL)
        current.append(preset)
        try saveCustomPresets(current, to: fileURL)
        return (preset, current)
    }

    nonisolated static func renameCustomPreset(
        id: String,
        newName: String,
        in fileURL: URL = defaultStorageURL
    ) throws -> [PurposePreset] {
        let trimmedName = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedName.isEmpty else {
            throw PurposePresetStoreError.emptyName
        }
        if PurposePreset.builtIn.contains(where: { $0.id == id }) {
            throw PurposePresetStoreError.cannotModifyBuiltIn
        }

        var current = loadCustomPresets(from: fileURL)
        guard let idx = current.firstIndex(where: { $0.id == id }) else {
            throw PurposePresetStoreError.presetNotFound
        }
        current[idx].name = trimmedName
        try saveCustomPresets(current, to: fileURL)
        return current
    }

    nonisolated static func deleteCustomPreset(
        id: String,
        in fileURL: URL = defaultStorageURL
    ) throws -> [PurposePreset] {
        if PurposePreset.builtIn.contains(where: { $0.id == id }) {
            throw PurposePresetStoreError.cannotModifyBuiltIn
        }

        var current = loadCustomPresets(from: fileURL)
        let before = current.count
        current.removeAll { $0.id == id }
        guard current.count != before else {
            throw PurposePresetStoreError.presetNotFound
        }
        try saveCustomPresets(current, to: fileURL)
        return current
    }

    nonisolated static func matchingPreset(
        for config: PurposePresetConfig,
        in presets: [PurposePreset]
    ) -> PurposePreset? {
        presets.first { $0.config.semanticallyMatches(config) }
    }
}

/// Estado puro de captura e vídeo para aplicação testável de presets por finalidade.
struct PurposePresetApplicationState: Equatable, Sendable {
    var selectedPresetIds: Set<String>
    var windowDeviceEnabled: Bool
    var customEnabled: Bool
    var customRatio: AspectRatioPreset
    var customWidth: Int
    var customHeight: Int
    var selectedThemes: Set<String>
    var scale: UInt8
    var fullPage: Bool
    var format: String
    var optimizePng: Bool
    var recordingQuality: RecordingQuality
    var videoExportProfile: FlowExportPreset

    init(
        selectedPresetIds: Set<String> = ["mobile-app", "tablet-app", "desktop-app"],
        windowDeviceEnabled: Bool = true,
        customEnabled: Bool = false,
        customRatio: AspectRatioPreset = .r16x9,
        customWidth: Int = 2560,
        customHeight: Int = 1440,
        selectedThemes: Set<String> = ["light", "dark"],
        scale: UInt8 = 2,
        fullPage: Bool = false,
        format: String = "png",
        optimizePng: Bool = false,
        recordingQuality: RecordingQuality = .high,
        videoExportProfile: FlowExportPreset = .retina
    ) {
        self.selectedPresetIds = selectedPresetIds
        self.windowDeviceEnabled = windowDeviceEnabled
        self.customEnabled = customEnabled
        self.customRatio = customRatio
        self.customWidth = customWidth
        self.customHeight = customHeight
        self.selectedThemes = selectedThemes
        self.scale = scale
        self.fullPage = fullPage
        self.format = format
        self.optimizePng = optimizePng
        self.recordingQuality = recordingQuality
        self.videoExportProfile = videoExportProfile
    }

    mutating func apply(_ preset: PurposePreset, availablePresetIds: Set<String>? = nil) {
        let norm = preset.config.normalized(availablePresetIds: availablePresetIds)
        selectedPresetIds = Set(norm.presetIds)
        windowDeviceEnabled = norm.includeWindow
        customEnabled = norm.customEnabled
        customRatio = norm.customRatio
        customWidth = norm.customWidth
        customHeight = norm.customHeight
        selectedThemes = Set(norm.themes)
        scale = norm.scale
        fullPage = norm.fullPage
        format = norm.format
        optimizePng = norm.optimizePng
        recordingQuality = norm.recordingQuality
        videoExportProfile = norm.videoExportProfile
    }

    func toPresetConfig() -> PurposePresetConfig {
        PurposePresetConfig(
            presetIds: selectedPresetIds.sorted(),
            includeWindow: windowDeviceEnabled,
            customEnabled: customEnabled,
            customRatioRaw: customRatio.rawValue,
            customWidth: customWidth,
            customHeight: customHeight,
            themes: selectedThemes.sorted(),
            scale: scale,
            fullPage: fullPage,
            format: format,
            optimizePng: optimizePng,
            recordingQualityRaw: recordingQuality.rawValue,
            videoExportProfile: videoExportProfile
        )
    }
}
