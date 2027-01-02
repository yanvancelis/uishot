import AVFoundation
import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

enum ExportedMediaKind: String, Codable, Hashable, Sendable {
    case gif
    case mp4

    var fileExtension: String {
        switch self {
        case .gif: return "gif"
        case .mp4: return "mp4"
        }
    }

    var badgeLabel: String {
        switch self {
        case .gif: return "GIF"
        case .mp4: return "MP4"
        }
    }
}

struct StudioExportedMedia: Identifiable, Hashable, Sendable {
    let id: UUID
    let createdAt: Date
    var name: String
    let kind: ExportedMediaKind
    var filename: String
    var filePath: String
    var thumbnailPath: String
    let duration: TimeInterval
    let bytesLen: UInt64
    let sourceTakeId: UUID?

    var fileURL: URL { URL(fileURLWithPath: filePath) }
    var thumbURL: URL { URL(fileURLWithPath: thumbnailPath) }

    var formattedSize: String {
        let mb = Double(bytesLen) / (1024.0 * 1024.0)
        if mb >= 1.0 {
            return String(format: "%.1f MB", mb)
        }
        return String(format: "%.0f KB", max(1.0, Double(bytesLen) / 1024.0))
    }
}

struct SavedFlowTake: Identifiable, Hashable, Sendable {
    let id: UUID
    var name: String
    let startedAt: Date
    let duration: TimeInterval
    let baseUrl: String
    let stepCount: Int
    let hasAudio: Bool
    let hasSystemAudio: Bool
    let hasWebcam: Bool
    let hasTranscript: Bool
    let folderURL: URL
    let thumbnailURL: URL

    init(
        id: UUID,
        name: String,
        startedAt: Date,
        duration: TimeInterval,
        baseUrl: String,
        stepCount: Int,
        hasAudio: Bool,
        hasSystemAudio: Bool = false,
        hasWebcam: Bool,
        hasTranscript: Bool,
        folderURL: URL,
        thumbnailURL: URL
    ) {
        self.id = id
        self.name = name
        self.startedAt = startedAt
        self.duration = duration
        self.baseUrl = baseUrl
        self.stepCount = stepCount
        self.hasAudio = hasAudio
        self.hasSystemAudio = hasSystemAudio
        self.hasWebcam = hasWebcam
        self.hasTranscript = hasTranscript
        self.folderURL = folderURL
        self.thumbnailURL = thumbnailURL
    }

    var displayHost: String {
        guard !baseUrl.isEmpty, let parsed = URL(string: baseUrl) else { return "" }
        return parsed.host ?? baseUrl
    }

    var formattedDate: String {
        let formatter = DateFormatter()
        formatter.dateStyle = .short
        formatter.timeStyle = .short
        return formatter.string(from: startedAt)
    }
}

struct LoadedFlowTake: Sendable {
    let session: RecordedFlowSession
    let pointerConfig: PointerConfig
    let webcamConfig: WebcamConfig
    let exportPreset: FlowExportPreset
    let autoZoomSegments: [AutoZoomSegment]
    let autoZoomConfig: AutoZoomConfig
    let audioMixConfig: AudioMixConfig

    init(
        session: RecordedFlowSession,
        pointerConfig: PointerConfig,
        webcamConfig: WebcamConfig,
        exportPreset: FlowExportPreset,
        autoZoomSegments: [AutoZoomSegment] = [],
        autoZoomConfig: AutoZoomConfig = AutoZoomConfig(),
        audioMixConfig: AudioMixConfig = AudioMixConfig()
    ) {
        self.session = session
        self.pointerConfig = pointerConfig
        self.webcamConfig = webcamConfig
        self.exportPreset = exportPreset
        self.autoZoomSegments = autoZoomSegments
        self.autoZoomConfig = autoZoomConfig
        self.audioMixConfig = audioMixConfig
    }
}

private struct PersistedFlowProject: Codable, Sendable {
    struct SizeDTO: Codable, Sendable {
        let width: Double
        let height: Double

        init(_ size: CGSize) {
            self.width = Double(size.width)
            self.height = Double(size.height)
        }

        var cgSize: CGSize { CGSize(width: width, height: height) }
    }

    struct PointDTO: Codable, Sendable {
        let x: Double
        let y: Double

        init(_ point: CGPoint) {
            self.x = Double(point.x)
            self.y = Double(point.y)
        }

        var cgPoint: CGPoint { CGPoint(x: x, y: y) }
    }

    struct PageFrameDTO: Codable, Sendable {
        let timestamp: TimeInterval
        let file: String
        let cssSize: SizeDTO
    }

    struct CameraFrameDTO: Codable, Sendable {
        let timestamp: TimeInterval
        let file: String
    }

    struct CursorSampleDTO: Codable, Sendable {
        let timestamp: TimeInterval
        let point: PointDTO
        let isVisible: Bool
        let isPressed: Bool
    }

    struct ClickEventDTO: Codable, Sendable {
        let timestamp: TimeInterval
        let point: PointDTO
    }

    struct StepDTO: Codable, Sendable {
        let id: UUID
        var title: String
        var url: String
        let timestamp: TimeInterval
        let kind: FlowStepKind
        let clickPoint: PointDTO?
        var selector: String?
        let file: String
        let cssSize: SizeDTO
        var isIncluded: Bool
    }

    let schemaVersion: Int
    let id: UUID
    var name: String
    let startedAt: Date
    let duration: TimeInterval
    let cssSize: SizeDTO
    let baseUrl: String
    let theme: String
    let presetId: String
    let pageColors: [String]
    var audioFile: String?
    var systemAudioFile: String?
    var audioMixConfig: AudioMixConfig?
    var transcript: [TranscriptSegment]
    var pointerConfig: PointerConfig
    var webcamConfig: WebcamConfig
    var exportPreset: FlowExportPreset
    var autoZoomSegments: [AutoZoomSegment]?
    var autoZoomConfig: AutoZoomConfig?
    let pageFrames: [PageFrameDTO]
    let cameraFrames: [CameraFrameDTO]
    let cursorSamples: [CursorSampleDTO]
    let clickEvents: [ClickEventDTO]
    var steps: [StepDTO]
}

enum FlowProjectStoreError: LocalizedError {
    case missingManifest
    case corruptedProject

    var errorDescription: String? {
        switch self {
        case .missingManifest:
            return "Não foi possível localizar o arquivo project.json deste take."
        case .corruptedProject:
            return "Os dados deste take parecem corrompidos ou incompletos."
        }
    }
}

enum FlowProjectStore {
    private static let manifestFilename = "project.json"
    private static let thumbnailFilename = "thumbnail.jpg"
    private static let audioFilename = "audio.m4a"

    nonisolated static func sanitizeFilename(_ raw: String, fallback: String = "Sem nome") -> String {
        let forbidden = CharacterSet(charactersIn: "/:\\*?\"<>|\r\n\t")
        let replaced = raw.unicodeScalars.map { forbidden.contains($0) ? "-" : String($0) }.joined()
        let collapsed = replaced
            .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: ".")))
        if collapsed.isEmpty {
            return fallback
        }
        return String(collapsed.prefix(80)).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    nonisolated static func uniqueURL(
        baseName: String,
        extension ext: String? = nil,
        in parentDir: URL,
        excluding currentURL: URL? = nil
    ) -> URL {
        let fm = FileManager.default
        let cleanBase = sanitizeFilename(baseName, fallback: "Sem nome")
        let cleanExt = ext?.trimmingCharacters(in: CharacterSet(charactersIn: ".")) ?? ""

        func candidate(_ index: Int) -> URL {
            let stem = index == 1 ? cleanBase : "\(cleanBase) \(index)"
            let filename = cleanExt.isEmpty ? stem : "\(stem).\(cleanExt)"
            return parentDir.appendingPathComponent(filename)
        }

        let currentStd = currentURL?.standardizedFileURL.path
        var idx = 1
        while idx < 1000 {
            let url = candidate(idx)
            let urlStd = url.standardizedFileURL.path
            if let currentStd, urlStd.caseInsensitiveCompare(currentStd) == .orderedSame {
                return url
            }
            if !fm.fileExists(atPath: url.path) {
                return url
            }
            idx += 1
        }
        return candidate(Int.random(in: 1000...9999))
    }

    @discardableResult
    nonisolated static func moveItemSafely(from src: URL, to dst: URL) throws -> URL {
        let fm = FileManager.default
        let srcPath = src.standardizedFileURL.path
        let dstPath = dst.standardizedFileURL.path
        if srcPath == dstPath {
            return dst
        }
        // Renomeio apenas de maiúsculas/minúsculas em APFS exige passo intermediário.
        if srcPath.caseInsensitiveCompare(dstPath) == .orderedSame {
            let temp = src.deletingLastPathComponent()
                .appendingPathComponent(".uishot-rename-\(UUID().uuidString)")
            try fm.moveItem(at: src, to: temp)
            try fm.moveItem(at: temp, to: dst)
            return dst
        }
        try fm.moveItem(at: src, to: dst)
        return dst
    }

    nonisolated private static func stepRelativePath(index: Int, title: String, used: inout Set<String>) -> String {
        let slug = FlowExporter.slugify(title)
        let prefix = String(format: "%02d-%@", index + 1, slug)
        var candidate = "steps/\(prefix).jpg"
        var n = 2
        while used.contains(candidate) {
            candidate = "steps/\(prefix)-\(n).jpg"
            n += 1
        }
        used.insert(candidate)
        return candidate
    }

    nonisolated private static func makeEncoder() -> JSONEncoder {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        return encoder
    }

    nonisolated private static func makeDecoder() -> JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }

    nonisolated private static func makeSummary(from project: PersistedFlowProject, folderURL: URL) -> SavedFlowTake {
        let thumbURL = folderURL.appendingPathComponent(thumbnailFilename)
        let hasMicAudio: Bool
        if let audioFile = project.audioFile {
            hasMicAudio = FileManager.default.fileExists(atPath: folderURL.appendingPathComponent(audioFile).path)
        } else {
            hasMicAudio = false
        }
        let hasSystemAudio: Bool
        if let sysFile = project.systemAudioFile {
            hasSystemAudio = FileManager.default.fileExists(atPath: folderURL.appendingPathComponent(sysFile).path)
        } else {
            hasSystemAudio = false
        }
        return SavedFlowTake(
            id: project.id,
            name: project.name,
            startedAt: project.startedAt,
            duration: project.duration,
            baseUrl: project.baseUrl,
            stepCount: project.steps.count,
            hasAudio: hasMicAudio || hasSystemAudio,
            hasSystemAudio: hasSystemAudio,
            hasWebcam: !project.cameraFrames.isEmpty,
            hasTranscript: !project.transcript.isEmpty,
            folderURL: folderURL,
            thumbnailURL: thumbURL
        )
    }

    nonisolated static func listTakes(in libraryDir: URL) -> [SavedFlowTake] {
        let fm = FileManager.default
        guard let children = try? fm.contentsOfDirectory(
            at: libraryDir,
            includingPropertiesForKeys: [.isDirectoryKey],
            options: [.skipsHiddenFiles]
        ) else {
            return []
        }

        let decoder = makeDecoder()
        var takes: [SavedFlowTake] = []
        for child in children {
            let manifestURL = child.appendingPathComponent(manifestFilename)
            guard fm.fileExists(atPath: manifestURL.path),
                  let data = try? Data(contentsOf: manifestURL),
                  let project = try? decoder.decode(PersistedFlowProject.self, from: data) else {
                continue
            }
            takes.append(makeSummary(from: project, folderURL: child))
        }
        return takes.sorted { $0.startedAt > $1.startedAt }
    }

    nonisolated static func saveNewTake(
        session: RecordedFlowSession,
        pointerConfig: PointerConfig,
        webcamConfig: WebcamConfig,
        exportPreset: FlowExportPreset,
        autoZoomSegments: [AutoZoomSegment]? = nil,
        autoZoomConfig: AutoZoomConfig? = nil,
        audioMixConfig: AudioMixConfig? = nil,
        in libraryDir: URL
    ) throws -> (summary: SavedFlowTake, folderURL: URL, persistedAudioURL: URL?, persistedSystemAudioURL: URL?) {
        let fm = FileManager.default
        try fm.createDirectory(at: libraryDir, withIntermediateDirectories: true)

        let folderURL = uniqueURL(baseName: session.name, in: libraryDir)

        let framesDir = folderURL.appendingPathComponent("frames", isDirectory: true)
        let cameraDir = folderURL.appendingPathComponent("camera", isDirectory: true)
        let stepsDir = folderURL.appendingPathComponent("steps", isDirectory: true)

        try fm.createDirectory(at: folderURL, withIntermediateDirectories: true)
        try fm.createDirectory(at: framesDir, withIntermediateDirectories: true)
        if !session.cameraFrames.isEmpty {
            try fm.createDirectory(at: cameraDir, withIntermediateDirectories: true)
        }
        if !session.steps.isEmpty {
            try fm.createDirectory(at: stepsDir, withIntermediateDirectories: true)
        }

        // Grava frames da tela
        var frameDTOs: [PersistedFlowProject.PageFrameDTO] = []
        frameDTOs.reserveCapacity(session.pageFrames.count)
        for (idx, frame) in session.pageFrames.enumerated() {
            let relPath = String(format: "frames/f-%04d.jpg", idx)
            let dst = folderURL.appendingPathComponent(relPath)
            try frame.jpegData.write(to: dst, options: .atomic)
            frameDTOs.append(
                PersistedFlowProject.PageFrameDTO(
                    timestamp: frame.timestamp,
                    file: relPath,
                    cssSize: .init(frame.cssSize)
                )
            )
        }

        // Grava frames da webcam
        var camDTOs: [PersistedFlowProject.CameraFrameDTO] = []
        camDTOs.reserveCapacity(session.cameraFrames.count)
        for (idx, frame) in session.cameraFrames.enumerated() {
            let relPath = String(format: "camera/c-%04d.jpg", idx)
            let dst = folderURL.appendingPathComponent(relPath)
            try frame.jpegData.write(to: dst, options: .atomic)
            camDTOs.append(
                PersistedFlowProject.CameraFrameDTO(
                    timestamp: frame.timestamp,
                    file: relPath
                )
            )
        }

        // Grava imagens dos passos com nomes legíveis no Finder
        var stepDTOs: [PersistedFlowProject.StepDTO] = []
        var usedStepPaths: Set<String> = []
        stepDTOs.reserveCapacity(session.steps.count)
        for (idx, step) in session.steps.enumerated() {
            let relPath = stepRelativePath(index: idx, title: step.title, used: &usedStepPaths)
            let dst = folderURL.appendingPathComponent(relPath)
            try step.jpegData.write(to: dst, options: .atomic)
            stepDTOs.append(
                PersistedFlowProject.StepDTO(
                    id: step.id,
                    title: step.title,
                    url: step.url,
                    timestamp: step.timestamp,
                    kind: step.kind,
                    clickPoint: step.clickCssPoint.map { .init($0) },
                    selector: step.selector,
                    file: relPath,
                    cssSize: .init(step.cssSize),
                    isIncluded: step.isIncluded
                )
            )
        }

        // Copia áudio narrado (se houver) com o mesmo nome do take
        var audioFileRef: String?
        var persistedAudioURL: URL?
        if let srcAudio = session.audioURL, fm.fileExists(atPath: srcAudio.path) {
            let ext = srcAudio.pathExtension.isEmpty ? "m4a" : srcAudio.pathExtension
            let cleanAudioName = "\(sanitizeFilename(session.name, fallback: "audio")).\(ext)"
            let dstAudio = folderURL.appendingPathComponent(cleanAudioName)
            try? fm.removeItem(at: dstAudio)
            try fm.copyItem(at: srcAudio, to: dstAudio)
            audioFileRef = cleanAudioName
            persistedAudioURL = dstAudio
        }

        // Copia áudio do sistema (se houver)
        var systemAudioFileRef: String?
        var persistedSystemAudioURL: URL?
        if let srcSysAudio = session.systemAudioURL, fm.fileExists(atPath: srcSysAudio.path) {
            let ext = srcSysAudio.pathExtension.isEmpty ? "m4a" : srcSysAudio.pathExtension
            let cleanSysName = "\(sanitizeFilename(session.name, fallback: "audio"))-sistema.\(ext)"
            let dstSys = folderURL.appendingPathComponent(cleanSysName)
            try? fm.removeItem(at: dstSys)
            try fm.copyItem(at: srcSysAudio, to: dstSys)
            systemAudioFileRef = cleanSysName
            persistedSystemAudioURL = dstSys
        }

        // Thumbnail 480px para exibição rápida na galeria de takes
        let thumbSourceData = session.pageFrames.first?.jpegData ?? session.steps.first?.jpegData
        let thumbURL = folderURL.appendingPathComponent(thumbnailFilename)
        if let data = thumbSourceData {
            writeThumbnail(from: data, to: thumbURL, maxPixelSize: 480)
        }

        let project = PersistedFlowProject(
            schemaVersion: 1,
            id: session.id,
            name: session.name,
            startedAt: session.startedAt,
            duration: session.duration,
            cssSize: .init(session.cssSize),
            baseUrl: session.baseUrl,
            theme: session.theme,
            presetId: session.presetId,
            pageColors: session.pageColors,
            audioFile: audioFileRef,
            systemAudioFile: systemAudioFileRef,
            audioMixConfig: audioMixConfig,
            transcript: session.transcript,
            pointerConfig: pointerConfig,
            webcamConfig: webcamConfig,
            exportPreset: exportPreset,
            autoZoomSegments: autoZoomSegments,
            autoZoomConfig: autoZoomConfig,
            pageFrames: frameDTOs,
            cameraFrames: camDTOs,
            cursorSamples: session.cursorSamples.map {
                .init(
                    timestamp: $0.timestamp,
                    point: .init($0.cssPoint),
                    isVisible: $0.isVisible,
                    isPressed: $0.isPressed
                )
            },
            clickEvents: session.clickEvents.map {
                .init(timestamp: $0.timestamp, point: .init($0.cssPoint))
            },
            steps: stepDTOs
        )

        let manifestURL = folderURL.appendingPathComponent(manifestFilename)
        let manifestData = try makeEncoder().encode(project)
        try manifestData.write(to: manifestURL, options: .atomic)

        return (makeSummary(from: project, folderURL: folderURL), folderURL, persistedAudioURL, persistedSystemAudioURL)
    }

    nonisolated static func updateTakeMetadata(
        folderURL: URL,
        name: String,
        steps: [RecordedFlowStep],
        transcript: [TranscriptSegment],
        pointerConfig: PointerConfig,
        webcamConfig: WebcamConfig,
        exportPreset: FlowExportPreset,
        autoZoomSegments: [AutoZoomSegment]? = nil,
        autoZoomConfig: AutoZoomConfig? = nil,
        audioMixConfig: AudioMixConfig? = nil
    ) throws -> (summary: SavedFlowTake, newFolderURL: URL, newAudioURL: URL?, newSystemAudioURL: URL?) {
        let fm = FileManager.default
        let manifestURL = folderURL.appendingPathComponent(manifestFilename)
        guard fm.fileExists(atPath: manifestURL.path) else {
            throw FlowProjectStoreError.missingManifest
        }
        let raw = try Data(contentsOf: manifestURL)
        var project = try makeDecoder().decode(PersistedFlowProject.self, from: raw)

        let stepsDir = folderURL.appendingPathComponent("steps", isDirectory: true)
        if !steps.isEmpty && !fm.fileExists(atPath: stepsDir.path) {
            try fm.createDirectory(at: stepsDir, withIntermediateDirectories: true)
        }

        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedName.isEmpty {
            project.name = trimmedName
        }
        project.transcript = transcript
        project.pointerConfig = pointerConfig
        project.webcamConfig = webcamConfig
        project.exportPreset = exportPreset
        if let autoZoomSegments {
            project.autoZoomSegments = autoZoomSegments
        }
        if let autoZoomConfig {
            project.autoZoomConfig = autoZoomConfig
        }
        if let audioMixConfig {
            project.audioMixConfig = audioMixConfig
        }

        var updatedSteps: [PersistedFlowProject.StepDTO] = []
        var usedStepPaths: Set<String> = []
        var keepFilenames: Set<String> = []
        updatedSteps.reserveCapacity(steps.count)
        for (idx, step) in steps.enumerated() {
            let relPath = stepRelativePath(index: idx, title: step.title, used: &usedStepPaths)
            let dst = folderURL.appendingPathComponent(relPath)
            keepFilenames.insert(dst.lastPathComponent)
            try step.jpegData.write(to: dst, options: .atomic)
            updatedSteps.append(
                PersistedFlowProject.StepDTO(
                    id: step.id,
                    title: step.title,
                    url: step.url,
                    timestamp: step.timestamp,
                    kind: step.kind,
                    clickPoint: step.clickCssPoint.map { .init($0) },
                    selector: step.selector,
                    file: relPath,
                    cssSize: .init(step.cssSize),
                    isIncluded: step.isIncluded
                )
            )
        }
        project.steps = updatedSteps

        // Remove arquivos antigos de passos renomeados/excluídos
        if let existingSteps = try? fm.contentsOfDirectory(at: stepsDir, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles]) {
            for file in existingSteps where !keepFilenames.contains(file.lastPathComponent) {
                try? fm.removeItem(at: file)
            }
        }

        // Mantém o arquivo de áudio com o mesmo nome do take
        if let currentAudio = project.audioFile {
            let oldAudioURL = folderURL.appendingPathComponent(currentAudio)
            if fm.fileExists(atPath: oldAudioURL.path) {
                let ext = oldAudioURL.pathExtension.isEmpty ? "m4a" : oldAudioURL.pathExtension
                let newAudioName = "\(sanitizeFilename(project.name, fallback: "audio")).\(ext)"
                if currentAudio != newAudioName {
                    let targetAudioURL = folderURL.appendingPathComponent(newAudioName)
                    _ = try? moveItemSafely(from: oldAudioURL, to: targetAudioURL)
                    if fm.fileExists(atPath: targetAudioURL.path) {
                        project.audioFile = newAudioName
                    }
                }
            }
        }
        if let currentSysAudio = project.systemAudioFile {
            let oldSysURL = folderURL.appendingPathComponent(currentSysAudio)
            if fm.fileExists(atPath: oldSysURL.path) {
                let ext = oldSysURL.pathExtension.isEmpty ? "m4a" : oldSysURL.pathExtension
                let newSysName = "\(sanitizeFilename(project.name, fallback: "audio"))-sistema.\(ext)"
                if currentSysAudio != newSysName {
                    let targetSysURL = folderURL.appendingPathComponent(newSysName)
                    _ = try? moveItemSafely(from: oldSysURL, to: targetSysURL)
                    if fm.fileExists(atPath: targetSysURL.path) {
                        project.systemAudioFile = newSysName
                    }
                }
            }
        }

        let encoded = try makeEncoder().encode(project)
        try encoded.write(to: manifestURL, options: .atomic)

        let targetFolder = uniqueURL(
            baseName: project.name,
            in: folderURL.deletingLastPathComponent(),
            excluding: folderURL
        )
        let finalFolderURL = (try? moveItemSafely(from: folderURL, to: targetFolder)) ?? folderURL
        let resolvedAudioURL = project.audioFile.map { finalFolderURL.appendingPathComponent($0) }
        let resolvedSysAudioURL = project.systemAudioFile.map { finalFolderURL.appendingPathComponent($0) }
        return (makeSummary(from: project, folderURL: finalFolderURL), finalFolderURL, resolvedAudioURL, resolvedSysAudioURL)
    }

    nonisolated static func renameTake(
        folderURL: URL,
        newName: String
    ) throws -> (summary: SavedFlowTake, newFolderURL: URL, newAudioURL: URL?, newSystemAudioURL: URL?) {
        let fm = FileManager.default
        let manifestURL = folderURL.appendingPathComponent(manifestFilename)
        guard fm.fileExists(atPath: manifestURL.path) else {
            throw FlowProjectStoreError.missingManifest
        }
        let raw = try Data(contentsOf: manifestURL)
        var project = try makeDecoder().decode(PersistedFlowProject.self, from: raw)
        let trimmed = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            let audioURL = project.audioFile.map { folderURL.appendingPathComponent($0) }
            let sysURL = project.systemAudioFile.map { folderURL.appendingPathComponent($0) }
            return (makeSummary(from: project, folderURL: folderURL), folderURL, audioURL, sysURL)
        }
        project.name = trimmed

        if let currentAudio = project.audioFile {
            let oldAudioURL = folderURL.appendingPathComponent(currentAudio)
            if fm.fileExists(atPath: oldAudioURL.path) {
                let ext = oldAudioURL.pathExtension.isEmpty ? "m4a" : oldAudioURL.pathExtension
                let newAudioName = "\(sanitizeFilename(trimmed, fallback: "audio")).\(ext)"
                if currentAudio != newAudioName {
                    let targetAudioURL = folderURL.appendingPathComponent(newAudioName)
                    _ = try? moveItemSafely(from: oldAudioURL, to: targetAudioURL)
                    if fm.fileExists(atPath: targetAudioURL.path) {
                        project.audioFile = newAudioName
                    }
                }
            }
        }
        if let currentSysAudio = project.systemAudioFile {
            let oldSysURL = folderURL.appendingPathComponent(currentSysAudio)
            if fm.fileExists(atPath: oldSysURL.path) {
                let ext = oldSysURL.pathExtension.isEmpty ? "m4a" : oldSysURL.pathExtension
                let newSysName = "\(sanitizeFilename(trimmed, fallback: "audio"))-sistema.\(ext)"
                if currentSysAudio != newSysName {
                    let targetSysURL = folderURL.appendingPathComponent(newSysName)
                    _ = try? moveItemSafely(from: oldSysURL, to: targetSysURL)
                    if fm.fileExists(atPath: targetSysURL.path) {
                        project.systemAudioFile = newSysName
                    }
                }
            }
        }

        let encoded = try makeEncoder().encode(project)
        try encoded.write(to: manifestURL, options: .atomic)

        let targetFolder = uniqueURL(
            baseName: trimmed,
            in: folderURL.deletingLastPathComponent(),
            excluding: folderURL
        )
        let finalFolderURL = (try? moveItemSafely(from: folderURL, to: targetFolder)) ?? folderURL
        let resolvedAudioURL = project.audioFile.map { finalFolderURL.appendingPathComponent($0) }
        let resolvedSysAudioURL = project.systemAudioFile.map { finalFolderURL.appendingPathComponent($0) }
        return (makeSummary(from: project, folderURL: finalFolderURL), finalFolderURL, resolvedAudioURL, resolvedSysAudioURL)
    }

    nonisolated static func loadTake(from folderURL: URL) throws -> LoadedFlowTake {
        let fm = FileManager.default
        let manifestURL = folderURL.appendingPathComponent(manifestFilename)
        guard fm.fileExists(atPath: manifestURL.path) else {
            throw FlowProjectStoreError.missingManifest
        }
        let raw = try Data(contentsOf: manifestURL)
        let project = try makeDecoder().decode(PersistedFlowProject.self, from: raw)

        let pageFrames: [RecordedPageFrame] = project.pageFrames.compactMap { dto in
            let url = folderURL.appendingPathComponent(dto.file)
            guard let data = try? Data(contentsOf: url) else { return nil }
            return RecordedPageFrame(
                timestamp: dto.timestamp,
                jpegData: data,
                cssSize: dto.cssSize.cgSize
            )
        }

        let cameraFrames: [RecordedCameraFrame] = project.cameraFrames.compactMap { dto in
            let url = folderURL.appendingPathComponent(dto.file)
            guard let data = try? Data(contentsOf: url) else { return nil }
            return RecordedCameraFrame(timestamp: dto.timestamp, jpegData: data)
        }

        let steps: [RecordedFlowStep] = project.steps.compactMap { dto in
            let url = folderURL.appendingPathComponent(dto.file)
            guard let data = try? Data(contentsOf: url) else { return nil }
            return RecordedFlowStep(
                id: dto.id,
                title: dto.title,
                url: dto.url,
                timestamp: dto.timestamp,
                kind: dto.kind,
                clickCssPoint: dto.clickPoint?.cgPoint,
                selector: dto.selector,
                jpegData: data,
                cssSize: dto.cssSize.cgSize,
                isIncluded: dto.isIncluded
            )
        }

        let audioURL: URL?
        if let audioFile = project.audioFile {
            let candidate = folderURL.appendingPathComponent(audioFile)
            audioURL = fm.fileExists(atPath: candidate.path) ? candidate : nil
        } else {
            audioURL = nil
        }
        let systemAudioURL: URL?
        if let sysFile = project.systemAudioFile {
            let candidate = folderURL.appendingPathComponent(sysFile)
            systemAudioURL = fm.fileExists(atPath: candidate.path) ? candidate : nil
        } else {
            systemAudioURL = nil
        }

        let session = RecordedFlowSession(
            id: project.id,
            name: project.name,
            projectFolderURL: folderURL,
            startedAt: project.startedAt,
            duration: project.duration,
            cssSize: project.cssSize.cgSize,
            baseUrl: project.baseUrl,
            theme: project.theme,
            presetId: project.presetId,
            pageColors: project.pageColors,
            audioURL: audioURL,
            systemAudioURL: systemAudioURL,
            transcript: project.transcript,
            pageFrames: pageFrames,
            cameraFrames: cameraFrames,
            cursorSamples: project.cursorSamples.map {
                RecordedCursorSample(
                    timestamp: $0.timestamp,
                    cssPoint: $0.point.cgPoint,
                    isVisible: $0.isVisible,
                    isPressed: $0.isPressed
                )
            },
            clickEvents: project.clickEvents.map {
                RecordedClickEvent(timestamp: $0.timestamp, cssPoint: $0.point.cgPoint)
            },
            steps: steps
        )

        return LoadedFlowTake(
            session: session,
            pointerConfig: project.pointerConfig,
            webcamConfig: project.webcamConfig,
            exportPreset: project.exportPreset,
            autoZoomSegments: project.autoZoomSegments ?? [],
            autoZoomConfig: project.autoZoomConfig ?? AutoZoomConfig(),
            audioMixConfig: project.audioMixConfig ?? AudioMixConfig()
        )
    }

    nonisolated static func deleteTake(at folderURL: URL) throws {
        let fm = FileManager.default
        guard fm.fileExists(atPath: folderURL.path) else { return }
        do {
            try fm.trashItem(at: folderURL, resultingItemURL: nil)
        } catch {
            try fm.removeItem(at: folderURL)
        }
    }

    nonisolated static func writeThumbnail(from imageData: Data, to url: URL, maxPixelSize: Int) {
        guard let source = CGImageSourceCreateWithData(imageData as CFData, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else {
            return
        }
        writeThumbnail(from: image, to: url, maxPixelSize: maxPixelSize)
    }

    nonisolated static func writeThumbnail(from image: CGImage, to url: URL, maxPixelSize: Int) {
        let srcW = image.width
        let srcH = image.height
        guard srcW > 0 && srcH > 0 else { return }
        let ratio = min(1.0, Double(maxPixelSize) / Double(max(srcW, srcH)))
        let dstW = max(1, Int((Double(srcW) * ratio).rounded()))
        let dstH = max(1, Int((Double(srcH) * ratio).rounded()))

        let colorSpace = CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: nil,
            width: dstW,
            height: dstH,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return }
        ctx.interpolationQuality = .high
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: dstW, height: dstH))
        guard let thumb = ctx.makeImage(),
              let dest = CGImageDestinationCreateWithURL(
                url as CFURL,
                UTType.jpeg.identifier as CFString,
                1,
                nil
              ) else { return }
        let opts: [CFString: Any] = [kCGImageDestinationLossyCompressionQuality: 0.80]
        CGImageDestinationAddImage(dest, thumb, opts as CFDictionary)
        _ = CGImageDestinationFinalize(dest)
    }
}

struct StudioSessionRecord: Identifiable, Hashable, Sendable {
    let id: UUID
    var name: String
    let createdAt: Date
    var updatedAt: Date
    var baseUrl: String
    let folderURL: URL
    let isLegacyTakeFolder: Bool
    var shots: [StudioShot]
    var takes: [SavedFlowTake]
    var exports: [StudioExportedMedia] = []

    var totalItemsCount: Int {
        shots.count + takes.count + exports.count
    }

    var previewThumbnailURLs: [URL] {
        let fm = FileManager.default
        var candidates: [(date: Date, url: URL)] = []

        for take in takes {
            if fm.fileExists(atPath: take.thumbnailURL.path) {
                candidates.append((take.startedAt, take.thumbnailURL))
            }
        }
        for export in exports {
            if fm.fileExists(atPath: export.thumbnailPath) {
                candidates.append((export.createdAt, export.thumbURL))
            } else if fm.fileExists(atPath: export.filePath) && export.kind == .gif {
                candidates.append((export.createdAt, export.fileURL))
            }
        }
        for shot in shots {
            if fm.fileExists(atPath: shot.thumbnailPath) {
                candidates.append((shot.createdAt, shot.thumbURL))
            } else if fm.fileExists(atPath: shot.filePath) {
                candidates.append((shot.createdAt, shot.fileURL))
            }
        }

        return candidates
            .sorted { $0.date > $1.date }
            .prefix(3)
            .map(\.url)
    }

    var coverThumbnailURL: URL? {
        previewThumbnailURLs.first
    }

    var summaryText: String {
        let printsCount = shots.count
        let videosCount = takes.count + exports.filter { $0.kind == .mp4 }.count
        let gifsCount = exports.filter { $0.kind == .gif }.count

        var parts: [String] = []
        if printsCount > 0 {
            parts.append("\(printsCount) \(printsCount == 1 ? "print" : "prints")")
        }
        if videosCount > 0 {
            parts.append("\(videosCount) \(videosCount == 1 ? "vídeo" : "vídeos")")
        }
        if gifsCount > 0 {
            parts.append("\(gifsCount) \(gifsCount == 1 ? "GIF" : "GIFs")")
        }
        return parts.isEmpty ? "Sessão vazia" : parts.joined(separator: " · ")
    }

    var displayHost: String {
        guard !baseUrl.isEmpty, let parsed = URL(string: baseUrl.contains("://") ? baseUrl : "https://\(baseUrl)") else {
            return ""
        }
        return parsed.host ?? baseUrl
    }

    var formattedDate: String {
        let formatter = DateFormatter()
        formatter.dateStyle = .short
        formatter.timeStyle = .short
        return formatter.string(from: updatedAt)
    }
}

private struct PersistedStudioSession: Codable, Sendable {
    struct ShotDTO: Codable, Sendable {
        let id: UUID
        let createdAt: Date
        let customName: String?
        let filename: String
        let relativeFilePath: String
        let relativeThumbPath: String
        let mime: String
        let presetId: String
        let theme: String
        let scale: UInt8
        let cssWidth: UInt32
        let cssHeight: UInt32
        let pixelWidth: UInt32
        let pixelHeight: UInt32
        let bytesLen: UInt64
        let elapsedMs: UInt64
    }

    struct ExportDTO: Codable, Sendable {
        let id: UUID
        let createdAt: Date
        let name: String
        let kind: ExportedMediaKind
        let filename: String
        let relativeFilePath: String
        let relativeThumbPath: String
        let duration: TimeInterval
        let bytesLen: UInt64
        let sourceTakeId: UUID?
    }

    let schemaVersion: Int
    let id: UUID
    var name: String
    let createdAt: Date
    var updatedAt: Date
    var baseUrl: String
    var shots: [ShotDTO]
    var takeFolderNames: [String]
    var exports: [ExportDTO]?
}

enum StudioSessionStore {
    private static let sessionManifestFilename = "session.json"
    private static let legacyProjectFilename = "project.json"

    nonisolated private static func makeEncoder() -> JSONEncoder {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        return encoder
    }

    nonisolated private static func makeDecoder() -> JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }

    nonisolated private static func relativePath(from base: URL, to file: URL) -> String {
        let basePath = base.standardizedFileURL.path
        let filePath = file.standardizedFileURL.path
        if filePath.hasPrefix(basePath + "/") {
            return String(filePath.dropFirst(basePath.count + 1))
        }
        return file.path
    }

    nonisolated private static func resolvePath(_ relOrAbs: String, under base: URL) -> URL {
        if relOrAbs.hasPrefix("/") {
            return URL(fileURLWithPath: relOrAbs)
        }
        return base.appendingPathComponent(relOrAbs)
    }

    nonisolated static func listSessions(in libraryDir: URL) -> [StudioSessionRecord] {
        let fm = FileManager.default
        guard let children = try? fm.contentsOfDirectory(
            at: libraryDir,
            includingPropertiesForKeys: [.isDirectoryKey],
            options: [.skipsHiddenFiles]
        ) else {
            return []
        }

        let decoder = makeDecoder()
        var sessions: [StudioSessionRecord] = []

        for child in children {
            let sessionManifestURL = child.appendingPathComponent(sessionManifestFilename)
            if fm.fileExists(atPath: sessionManifestURL.path),
               let data = try? Data(contentsOf: sessionManifestURL),
               let persisted = try? decoder.decode(PersistedStudioSession.self, from: data) {
                let resolvedShots: [StudioShot] = persisted.shots.compactMap { dto in
                    let fileURL = resolvePath(dto.relativeFilePath, under: child)
                    guard fm.fileExists(atPath: fileURL.path) else { return nil }
                    let thumbURL = resolvePath(dto.relativeThumbPath, under: child)
                    let finalThumbPath = fm.fileExists(atPath: thumbURL.path) ? thumbURL.path : fileURL.path
                    return StudioShot(
                        id: dto.id,
                        createdAt: dto.createdAt,
                        customName: dto.customName,
                        filename: dto.filename,
                        filePath: fileURL.path,
                        thumbnailPath: finalThumbPath,
                        mime: dto.mime,
                        presetId: dto.presetId,
                        theme: dto.theme,
                        scale: dto.scale,
                        cssWidth: dto.cssWidth,
                        cssHeight: dto.cssHeight,
                        pixelWidth: dto.pixelWidth,
                        pixelHeight: dto.pixelHeight,
                        bytesLen: dto.bytesLen,
                        elapsedMs: dto.elapsedMs
                    )
                }

                let resolvedExports: [StudioExportedMedia] = (persisted.exports ?? []).compactMap { dto in
                    let fileURL = resolvePath(dto.relativeFilePath, under: child)
                    guard fm.fileExists(atPath: fileURL.path) else { return nil }
                    let thumbURL = resolvePath(dto.relativeThumbPath, under: child)
                    let finalThumbPath = fm.fileExists(atPath: thumbURL.path) ? thumbURL.path : fileURL.path
                    return StudioExportedMedia(
                        id: dto.id,
                        createdAt: dto.createdAt,
                        name: dto.name,
                        kind: dto.kind,
                        filename: dto.filename,
                        filePath: fileURL.path,
                        thumbnailPath: finalThumbPath,
                        duration: dto.duration,
                        bytesLen: dto.bytesLen,
                        sourceTakeId: dto.sourceTakeId
                    )
                }.sorted { $0.createdAt > $1.createdAt }

                let takesDir = child.appendingPathComponent("takes", isDirectory: true)
                let takes = FlowProjectStore.listTakes(in: takesDir)

                let latestTakeDate = takes.first?.startedAt ?? .distantPast
                let latestShotDate = resolvedShots.map(\.createdAt).max() ?? .distantPast
                let latestExportDate = resolvedExports.first?.createdAt ?? .distantPast
                let effectiveUpdated = max(persisted.updatedAt, max(latestTakeDate, max(latestShotDate, latestExportDate)))

                sessions.append(
                    StudioSessionRecord(
                        id: persisted.id,
                        name: persisted.name,
                        createdAt: persisted.createdAt,
                        updatedAt: effectiveUpdated,
                        baseUrl: persisted.baseUrl,
                        folderURL: child,
                        isLegacyTakeFolder: false,
                        shots: resolvedShots,
                        takes: takes,
                        exports: resolvedExports
                    )
                )
                continue
            }

            // Compatibilidade com takes avulsos gravados antes da unificação por sessão
            let legacyManifestURL = child.appendingPathComponent(legacyProjectFilename)
            if fm.fileExists(atPath: legacyManifestURL.path) {
                let matches = FlowProjectStore.listTakes(in: libraryDir).filter { $0.folderURL.standardizedFileURL == child.standardizedFileURL }
                if let legacyTake = matches.first {
                    sessions.append(
                        StudioSessionRecord(
                            id: legacyTake.id,
                            name: legacyTake.name,
                            createdAt: legacyTake.startedAt,
                            updatedAt: legacyTake.startedAt,
                            baseUrl: legacyTake.baseUrl,
                            folderURL: child,
                            isLegacyTakeFolder: true,
                            shots: [],
                            takes: [legacyTake],
                            exports: []
                        )
                    )
                }
            }
        }

        return sessions.sorted { $0.updatedAt > $1.updatedAt }
    }

    nonisolated static func createSession(
        name: String,
        baseUrl: String,
        in libraryDir: URL
    ) throws -> StudioSessionRecord {
        let fm = FileManager.default
        try fm.createDirectory(at: libraryDir, withIntermediateDirectories: true)

        let id = UUID()
        let now = Date()
        let folderURL = FlowProjectStore.uniqueURL(baseName: name, in: libraryDir)

        try fm.createDirectory(at: folderURL.appendingPathComponent("shots", isDirectory: true), withIntermediateDirectories: true)
        try fm.createDirectory(at: folderURL.appendingPathComponent("takes", isDirectory: true), withIntermediateDirectories: true)
        try fm.createDirectory(at: folderURL.appendingPathComponent("exports", isDirectory: true), withIntermediateDirectories: true)

        let record = StudioSessionRecord(
            id: id,
            name: name,
            createdAt: now,
            updatedAt: now,
            baseUrl: baseUrl,
            folderURL: folderURL,
            isLegacyTakeFolder: false,
            shots: [],
            takes: [],
            exports: []
        )
        try saveSessionManifest(record)
        return record
    }

    nonisolated static func saveSessionManifest(_ session: StudioSessionRecord) throws {
        guard !session.isLegacyTakeFolder else { return }
        let shotDTOs = session.shots.map { shot in
            PersistedStudioSession.ShotDTO(
                id: shot.id,
                createdAt: shot.createdAt,
                customName: shot.customName,
                filename: shot.filename,
                relativeFilePath: relativePath(from: session.folderURL, to: shot.fileURL),
                relativeThumbPath: relativePath(from: session.folderURL, to: shot.thumbURL),
                mime: shot.mime,
                presetId: shot.presetId,
                theme: shot.theme,
                scale: shot.scale,
                cssWidth: shot.cssWidth,
                cssHeight: shot.cssHeight,
                pixelWidth: shot.pixelWidth,
                pixelHeight: shot.pixelHeight,
                bytesLen: shot.bytesLen,
                elapsedMs: shot.elapsedMs
            )
        }
        let exportDTOs = session.exports.map { export in
            PersistedStudioSession.ExportDTO(
                id: export.id,
                createdAt: export.createdAt,
                name: export.name,
                kind: export.kind,
                filename: export.filename,
                relativeFilePath: relativePath(from: session.folderURL, to: export.fileURL),
                relativeThumbPath: relativePath(from: session.folderURL, to: export.thumbURL),
                duration: export.duration,
                bytesLen: export.bytesLen,
                sourceTakeId: export.sourceTakeId
            )
        }
        let persisted = PersistedStudioSession(
            schemaVersion: 2,
            id: session.id,
            name: session.name,
            createdAt: session.createdAt,
            updatedAt: session.updatedAt,
            baseUrl: session.baseUrl,
            shots: shotDTOs,
            takeFolderNames: session.takes.map { $0.folderURL.lastPathComponent },
            exports: exportDTOs
        )
        let url = session.folderURL.appendingPathComponent(sessionManifestFilename)
        let data = try makeEncoder().encode(persisted)
        try data.write(to: url, options: .atomic)
    }

    nonisolated private static func reroot(_ url: URL, from oldBase: URL, to newBase: URL) -> URL {
        let rel = relativePath(from: oldBase, to: url)
        if rel.hasPrefix("/") {
            return url
        }
        return newBase.appendingPathComponent(rel)
    }

    nonisolated static func renameSession(_ session: StudioSessionRecord, newName: String) throws -> StudioSessionRecord {
        let trimmed = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return session }
        var updated = session
        updated.name = trimmed
        updated.updatedAt = Date()
        if session.isLegacyTakeFolder {
            let result = try FlowProjectStore.renameTake(folderURL: session.folderURL, newName: trimmed)
            updated.takes = [result.summary]
            return StudioSessionRecord(
                id: updated.id,
                name: updated.name,
                createdAt: updated.createdAt,
                updatedAt: updated.updatedAt,
                baseUrl: updated.baseUrl,
                folderURL: result.newFolderURL,
                isLegacyTakeFolder: true,
                shots: updated.shots,
                takes: [result.summary],
                exports: updated.exports
            )
        } else {
            try saveSessionManifest(updated)
            let oldFolder = session.folderURL
            let targetFolder = FlowProjectStore.uniqueURL(
                baseName: trimmed,
                in: oldFolder.deletingLastPathComponent(),
                excluding: oldFolder
            )
            let newFolder = (try? FlowProjectStore.moveItemSafely(from: oldFolder, to: targetFolder)) ?? oldFolder

            let rerootedShots = updated.shots.map { shot in
                var copy = shot
                copy.filePath = reroot(shot.fileURL, from: oldFolder, to: newFolder).path
                copy.thumbnailPath = reroot(shot.thumbURL, from: oldFolder, to: newFolder).path
                return copy
            }
            let rerootedTakes = updated.takes.map { take in
                let newTakeFolder = reroot(take.folderURL, from: oldFolder, to: newFolder)
                let newThumbURL = reroot(take.thumbnailURL, from: oldFolder, to: newFolder)
                return SavedFlowTake(
                    id: take.id,
                    name: take.name,
                    startedAt: take.startedAt,
                    duration: take.duration,
                    baseUrl: take.baseUrl,
                    stepCount: take.stepCount,
                    hasAudio: take.hasAudio,
                    hasSystemAudio: take.hasSystemAudio,
                    hasWebcam: take.hasWebcam,
                    hasTranscript: take.hasTranscript,
                    folderURL: newTakeFolder,
                    thumbnailURL: newThumbURL
                )
            }
            let rerootedExports = updated.exports.map { export in
                var copy = export
                copy.filePath = reroot(export.fileURL, from: oldFolder, to: newFolder).path
                copy.thumbnailPath = reroot(export.thumbURL, from: oldFolder, to: newFolder).path
                return copy
            }

            return StudioSessionRecord(
                id: updated.id,
                name: updated.name,
                createdAt: updated.createdAt,
                updatedAt: updated.updatedAt,
                baseUrl: updated.baseUrl,
                folderURL: newFolder,
                isLegacyTakeFolder: false,
                shots: rerootedShots,
                takes: rerootedTakes,
                exports: rerootedExports
            )
        }
    }

    nonisolated static func renameShot(
        _ shot: StudioShot,
        in session: StudioSessionRecord,
        newName: String
    ) throws -> StudioSessionRecord {
        let trimmed = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return session }

        let oldFileURL = shot.fileURL
        let ext = oldFileURL.pathExtension.isEmpty ? "png" : oldFileURL.pathExtension
        let parentDir = oldFileURL.deletingLastPathComponent()
        let targetFileURL = FlowProjectStore.uniqueURL(
            baseName: trimmed,
            extension: ext,
            in: parentDir,
            excluding: oldFileURL
        )
        let finalFileURL = (try? FlowProjectStore.moveItemSafely(from: oldFileURL, to: targetFileURL)) ?? oldFileURL

        var finalThumbURL = shot.thumbURL
        if shot.thumbnailPath != shot.filePath && FileManager.default.fileExists(atPath: shot.thumbnailPath) {
            let newStem = finalFileURL.deletingPathExtension().lastPathComponent
            let targetThumbURL = shot.thumbURL.deletingLastPathComponent()
                .appendingPathComponent("\(newStem).thumb.jpg")
            if let movedThumb = try? FlowProjectStore.moveItemSafely(from: shot.thumbURL, to: targetThumbURL) {
                finalThumbURL = movedThumb
            }
        } else if shot.thumbnailPath == shot.filePath {
            finalThumbURL = finalFileURL
        }

        var updated = session
        if let idx = updated.shots.firstIndex(where: { $0.id == shot.id }) {
            updated.shots[idx].customName = trimmed
            updated.shots[idx].filename = finalFileURL.lastPathComponent
            updated.shots[idx].filePath = finalFileURL.path
            updated.shots[idx].thumbnailPath = finalThumbURL.path
        }
        updated.updatedAt = Date()
        try saveSessionManifest(updated)
        return updated
    }

    nonisolated static func deleteSession(at folderURL: URL) throws {
        try FlowProjectStore.deleteTake(at: folderURL)
    }

    nonisolated static func deleteShot(_ shot: StudioShot, from session: StudioSessionRecord) throws -> StudioSessionRecord {
        let fm = FileManager.default
        if fm.fileExists(atPath: shot.filePath) {
            do {
                try fm.trashItem(at: shot.fileURL, resultingItemURL: nil)
            } catch {
                try? fm.removeItem(at: shot.fileURL)
            }
        }
        if shot.thumbnailPath != shot.filePath && fm.fileExists(atPath: shot.thumbnailPath) {
            try? fm.removeItem(at: shot.thumbURL)
        }
        var updated = session
        updated.shots.removeAll { $0.id == shot.id }
        updated.updatedAt = Date()
        try saveSessionManifest(updated)
        return updated
    }

    nonisolated static func generateExportThumbnail(
        for fileURL: URL,
        kind: ExportedMediaKind,
        fallbackJpegData: Data?,
        to thumbURL: URL
    ) async {
        let fm = FileManager.default
        try? fm.createDirectory(at: thumbURL.deletingLastPathComponent(), withIntermediateDirectories: true)

        switch kind {
        case .gif:
            if let source = CGImageSourceCreateWithURL(fileURL as CFURL, nil),
               let cgImage = CGImageSourceCreateImageAtIndex(source, 0, nil) {
                FlowProjectStore.writeThumbnail(from: cgImage, to: thumbURL, maxPixelSize: 480)
                return
            }
        case .mp4:
            let asset = AVURLAsset(url: fileURL)
            let generator = AVAssetImageGenerator(asset: asset)
            generator.appliesPreferredTrackTransform = true
            generator.maximumSize = CGSize(width: 960, height: 960)
            if let result = try? await generator.image(at: .zero) {
                FlowProjectStore.writeThumbnail(from: result.image, to: thumbURL, maxPixelSize: 480)
                return
            }
        }

        if let fallbackJpegData {
            FlowProjectStore.writeThumbnail(from: fallbackJpegData, to: thumbURL, maxPixelSize: 480)
        }
    }

    nonisolated static func renameExportedMedia(
        _ media: StudioExportedMedia,
        in session: StudioSessionRecord,
        newName: String
    ) throws -> StudioSessionRecord {
        let trimmed = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return session }

        let oldFileURL = media.fileURL
        let parentDir = oldFileURL.deletingLastPathComponent()
        let targetFileURL = FlowProjectStore.uniqueURL(
            baseName: trimmed,
            extension: media.kind.fileExtension,
            in: parentDir,
            excluding: oldFileURL
        )
        let finalFileURL = (try? FlowProjectStore.moveItemSafely(from: oldFileURL, to: targetFileURL)) ?? oldFileURL

        var updated = session
        if let idx = updated.exports.firstIndex(where: { $0.id == media.id }) {
            updated.exports[idx].name = trimmed
            updated.exports[idx].filename = finalFileURL.lastPathComponent
            updated.exports[idx].filePath = finalFileURL.path
        }
        updated.updatedAt = Date()
        try saveSessionManifest(updated)
        return updated
    }

    nonisolated static func deleteExportedMedia(
        _ media: StudioExportedMedia,
        from session: StudioSessionRecord
    ) throws -> StudioSessionRecord {
        let fm = FileManager.default
        if fm.fileExists(atPath: media.filePath) {
            do {
                try fm.trashItem(at: media.fileURL, resultingItemURL: nil)
            } catch {
                try? fm.removeItem(at: media.fileURL)
            }
        }
        if media.thumbnailPath != media.filePath && fm.fileExists(atPath: media.thumbnailPath) {
            try? fm.removeItem(at: media.thumbURL)
        }
        var updated = session
        updated.exports.removeAll { $0.id == media.id }
        updated.updatedAt = Date()
        try saveSessionManifest(updated)
        return updated
    }
}
