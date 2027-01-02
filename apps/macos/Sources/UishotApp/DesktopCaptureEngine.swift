import AppKit
import CoreGraphics
import CoreImage
import CoreMedia
import Foundation
import ImageIO
import ScreenCaptureKit
import UniformTypeIdentifiers

enum CaptureSourceChannel: String, CaseIterable, Identifiable, Sendable {
    case browser
    case desktop

    var id: String { rawValue }
}

struct DesktopDisplaySource: Identifiable, Hashable {
    let id: CGDirectDisplayID
    let displayID: CGDirectDisplayID
    let name: String
    let frame: CGRect
    let scaleFactor: CGFloat
    let isPrimary: Bool
    let thumbnail: NSImage?

    static func == (lhs: DesktopDisplaySource, rhs: DesktopDisplaySource) -> Bool {
        lhs.displayID == rhs.displayID &&
        lhs.name == rhs.name &&
        lhs.frame == rhs.frame &&
        lhs.scaleFactor == rhs.scaleFactor &&
        lhs.isPrimary == rhs.isPrimary
    }

    func hash(into hasher: inout Hasher) {
        hasher.combine(displayID)
        hasher.combine(name)
        hasher.combine(frame.origin.x)
        hasher.combine(frame.origin.y)
        hasher.combine(frame.size.width)
        hasher.combine(frame.size.height)
        hasher.combine(scaleFactor)
        hasher.combine(isPrimary)
    }

    var resolutionLabel: String {
        "\(Int(frame.width.rounded()))×\(Int(frame.height.rounded()))"
    }
}

struct DesktopWindowSource: Identifiable, Hashable {
    let id: CGWindowID
    let windowID: CGWindowID
    let title: String
    let appName: String
    let bundleIdentifier: String?
    let processID: pid_t
    let frame: CGRect
    let appIcon: NSImage?
    let thumbnail: NSImage?

    static func == (lhs: DesktopWindowSource, rhs: DesktopWindowSource) -> Bool {
        lhs.windowID == rhs.windowID &&
        lhs.title == rhs.title &&
        lhs.appName == rhs.appName &&
        lhs.frame == rhs.frame
    }

    func hash(into hasher: inout Hasher) {
        hasher.combine(windowID)
        hasher.combine(title)
        hasher.combine(appName)
        hasher.combine(frame.origin.x)
        hasher.combine(frame.origin.y)
        hasher.combine(frame.size.width)
        hasher.combine(frame.size.height)
    }

    var displayTitle: String {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? appName : trimmed
    }

    var resolutionLabel: String {
        "\(Int(frame.width.rounded()))×\(Int(frame.height.rounded()))"
    }
}

enum DesktopCaptureTarget: Equatable {
    case display(DesktopDisplaySource)
    case window(DesktopWindowSource)

    var idString: String {
        switch self {
        case .display(let d): return "display-\(d.displayID)"
        case .window(let w): return "window-\(w.windowID)"
        }
    }

    var displayName: String {
        switch self {
        case .display(let d): return d.name
        case .window(let w): return w.displayTitle
        }
    }

    var subtitle: String {
        switch self {
        case .display(let d):
            return d.isPrimary ? "Tela principal · \(d.resolutionLabel)" : "Tela · \(d.resolutionLabel)"
        case .window(let w):
            let app = w.appName.trimmingCharacters(in: .whitespacesAndNewlines)
            if app.isEmpty || app == w.displayTitle {
                return w.resolutionLabel
            }
            return "\(app) · \(w.resolutionLabel)"
        }
    }

    var logicalSize: CGSize {
        switch self {
        case .display(let d):
            return CGSize(width: max(2, d.frame.width), height: max(2, d.frame.height))
        case .window(let w):
            return CGSize(width: max(2, w.frame.width), height: max(2, w.frame.height))
        }
    }

    var isDisplay: Bool {
        if case .display = self { return true }
        return false
    }

    var isWindow: Bool {
        if case .window = self { return true }
        return false
    }

    var displayLabelForSession: String {
        switch self {
        case .display(let d): return d.name
        case .window(let w):
            let app = w.appName.trimmingCharacters(in: .whitespacesAndNewlines)
            return app.isEmpty ? w.displayTitle : app
        }
    }

    var sessionSlug: String {
        let raw: String
        switch self {
        case .display(let d): raw = d.name
        case .window(let w): raw = w.appName.isEmpty ? w.displayTitle : w.appName
        }
        return FlowProjectStore.sanitizeFilename(raw, fallback: isDisplay ? "tela" : "janela")
    }

    var icon: NSImage? {
        switch self {
        case .display: return nil
        case .window(let w): return w.appIcon
        }
    }

    var sfSymbolName: String {
        switch self {
        case .display: return "display"
        case .window: return "macwindow"
        }
    }

    var thumbnail: NSImage? {
        switch self {
        case .display(let d): return d.thumbnail
        case .window(let w): return w.thumbnail
        }
    }

    var cgFrame: CGRect {
        switch self {
        case .display(let d): return d.frame
        case .window(let w): return w.frame
        }
    }

    var displayIDForScreen: CGDirectDisplayID? {
        switch self {
        case .display(let d):
            return d.displayID
        case .window(let w):
            let center = CGPoint(x: w.frame.midX, y: w.frame.midY)
            var matched: CGDirectDisplayID = 0
            var count: UInt32 = 0
            if CGGetDisplaysWithPoint(center, 1, &matched, &count) == .success, count > 0 {
                return matched
            }
            return CGMainDisplayID()
        }
    }
}

enum DesktopCaptureError: LocalizedError {
    case permissionDenied
    case targetUnavailable
    case captureFailed(String)

    var errorDescription: String? {
        switch self {
        case .permissionDenied:
            return "Permissão de Gravação de Tela necessária para capturar janelas e telas."
        case .targetUnavailable:
            return "A janela ou tela selecionada não está mais disponível."
        case .captureFailed(let detail):
            return "Falha ao capturar tela: \(detail)"
        }
    }
}

enum DesktopColorExtractor {
    nonisolated static func extractPalette(from cgImage: CGImage, maxColors: Int = 6) -> [String] {
        let side = 48
        let bytesPerRow = side * 4
        var buffer = [UInt8](repeating: 0, count: side * bytesPerRow)
        guard let colorSpace = CGColorSpace(name: CGColorSpace.sRGB),
              let ctx = CGContext(
                data: &buffer,
                width: side,
                height: side,
                bitsPerComponent: 8,
                bytesPerRow: bytesPerRow,
                space: colorSpace,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
              ) else {
            return PointerColorUtils.curatedSwatches
        }
        ctx.interpolationQuality = .medium
        ctx.draw(cgImage, in: CGRect(x: 0, y: 0, width: side, height: side))

        struct Bucket {
            var count: Int = 0
            var rSum: Int = 0
            var gSum: Int = 0
            var bSum: Int = 0
        }

        var buckets: [Int: Bucket] = [:]
        for i in stride(from: 0, to: buffer.count, by: 4) {
            let a = buffer[i + 3]
            if a < 180 { continue }
            let r = Int(buffer[i])
            let g = Int(buffer[i + 1])
            let b = Int(buffer[i + 2])

            let maxC = max(r, max(g, b))
            let minC = min(r, min(g, b))
            let delta = maxC - minC
            let brightness = Double(maxC) / 255.0
            let saturation = maxC == 0 ? 0.0 : Double(delta) / Double(maxC)

            // Ignora fundos quase pretos, brancos ou cinzas neutros.
            if brightness < 0.16 || brightness > 0.96 || saturation < 0.24 {
                continue
            }

            let key = ((r >> 5) << 6) | ((g >> 5) << 3) | (b >> 5)
            var bucket = buckets[key] ?? Bucket()
            bucket.count += 1
            bucket.rSum += r
            bucket.gSum += g
            bucket.bSum += b
            buckets[key] = bucket
        }

        let sorted = buckets.values.sorted { $0.count > $1.count }
        var pickedRGB: [(Int, Int, Int)] = []
        var hexes: [String] = []

        for bucket in sorted {
            guard bucket.count > 0 else { continue }
            let r = bucket.rSum / bucket.count
            let g = bucket.gSum / bucket.count
            let b = bucket.bSum / bucket.count

            let tooClose = pickedRGB.contains { existing in
                let dr = existing.0 - r
                let dg = existing.1 - g
                let db = existing.2 - b
                return (dr * dr + dg * dg + db * db) < 42 * 42
            }
            if tooClose { continue }

            pickedRGB.append((r, g, b))
            hexes.append(String(format: "#%02X%02X%02X", r, g, b))
            if hexes.count >= maxColors { break }
        }

        if hexes.isEmpty {
            return PointerColorUtils.curatedSwatches
        }
        for fallback in PointerColorUtils.curatedSwatches where hexes.count < maxColors {
            if !hexes.contains(fallback) {
                hexes.append(fallback)
            }
        }
        return hexes
    }
}

enum DesktopSourceDiscovery {
    private static let excludedBundleIDs: Set<String> = [
        "com.apple.dock",
        "com.apple.WindowManager",
        "com.apple.controlcenter",
        "com.apple.notificationcenterui",
        "com.apple.screencaptureui",
        "com.apple.loginwindow",
        "com.apple.systemuiserver",
    ]

    static func hasPermission() -> Bool {
        CGPreflightScreenCaptureAccess()
    }

    static func requestPermissionAndOpenSettings() {
        _ = CGRequestScreenCaptureAccess()
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture") {
            NSWorkspace.shared.open(url)
        }
    }

    @MainActor
    static func relaunchCurrentApp() {
        let appURL = Bundle.main.bundleURL
        let config = NSWorkspace.OpenConfiguration()
        config.createsNewApplicationInstance = true
        config.activates = true
        NSWorkspace.shared.openApplication(at: appURL, configuration: config) { _, _ in
            Task { @MainActor in
                NSApp.terminate(nil)
            }
        }
    }

    private static func screenInfo(for displayID: CGDirectDisplayID) -> (name: String, scale: CGFloat, isPrimary: Bool) {
        let isPrimary = displayID == CGMainDisplayID()
        let key = NSDeviceDescriptionKey("NSScreenNumber")
        if let screen = NSScreen.screens.first(where: { ($0.deviceDescription[key] as? CGDirectDisplayID) == displayID }) {
            let cleanName = screen.localizedName.trimmingCharacters(in: .whitespacesAndNewlines)
            return (
                cleanName.isEmpty ? (isPrimary ? "Tela principal" : "Monitor") : cleanName,
                max(1.0, screen.backingScaleFactor),
                isPrimary
            )
        }
        return (isPrimary ? "Tela principal" : "Monitor \(displayID)", 2.0, isPrimary)
    }

    private static func evenSize(width: CGFloat, height: CGFloat, maxWidth: CGFloat) -> (Int, Int) {
        let safeW = max(2, width)
        let safeH = max(2, height)
        let ratio = safeW > maxWidth ? (maxWidth / safeW) : 1.0
        var w = Int((safeW * ratio).rounded())
        var h = Int((safeH * ratio).rounded())
        if w % 2 != 0 { w -= 1 }
        if h % 2 != 0 { h -= 1 }
        return (max(2, w), max(2, h))
    }

    private static func appIcon(for pid: pid_t) -> NSImage? {
        NSRunningApplication(processIdentifier: pid)?.icon
    }

    static func loadSources(generateThumbnails: Bool = true) async throws -> (displays: [DesktopDisplaySource], windows: [DesktopWindowSource]) {
        let content: SCShareableContent
        do {
            content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        } catch {
            if !hasPermission() {
                throw DesktopCaptureError.permissionDenied
            }
            let nsErr = error as NSError
            if nsErr.domain == SCStreamErrorDomain && nsErr.code == SCStreamError.userDeclined.rawValue {
                throw DesktopCaptureError.permissionDenied
            }
            throw DesktopCaptureError.captureFailed(error.localizedDescription)
        }

        let ownPID = ProcessInfo.processInfo.processIdentifier
        let ownBundleID = Bundle.main.bundleIdentifier
        let ownApps = content.applications.filter { app in
            app.processID == ownPID || (ownBundleID != nil && app.bundleIdentifier == ownBundleID)
        }

        let rawDisplays = content.displays.sorted { lhs, rhs in
            let mainID = CGMainDisplayID()
            if lhs.displayID == mainID { return true }
            if rhs.displayID == mainID { return false }
            return lhs.displayID < rhs.displayID
        }

        let rawWindows = content.windows.filter { win in
            guard win.windowLayer == 0 else { return false }
            guard win.isOnScreen else { return false }
            guard win.frame.width >= 120, win.frame.height >= 80 else { return false }
            guard let app = win.owningApplication else { return false }
            if app.processID == ownPID { return false }
            if let ownBundleID, app.bundleIdentifier == ownBundleID { return false }
            if excludedBundleIDs.contains(app.bundleIdentifier) { return false }
            let cleanTitle = (win.title ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let cleanApp = app.applicationName.trimmingCharacters(in: .whitespacesAndNewlines)
            return !cleanTitle.isEmpty || !cleanApp.isEmpty
        }.sorted { lhs, rhs in
            let appA = lhs.owningApplication?.applicationName ?? ""
            let appB = rhs.owningApplication?.applicationName ?? ""
            if appA != appB { return appA.localizedCaseInsensitiveCompare(appB) == .orderedAscending }
            let areaA = lhs.frame.width * lhs.frame.height
            let areaB = rhs.frame.width * rhs.frame.height
            return areaA > areaB
        }

        let displayThumbnails = generateThumbnails
            ? await captureDisplayThumbnails(displays: rawDisplays, excludingApps: ownApps)
            : [:]
        let windowThumbnails = generateThumbnails
            ? await captureWindowThumbnails(windows: rawWindows)
            : [:]

        let displays: [DesktopDisplaySource] = rawDisplays.map { disp in
            let info = screenInfo(for: disp.displayID)
            let cgThumb = displayThumbnails[disp.displayID]
            let nsThumb = cgThumb.map { NSImage(cgImage: $0, size: NSSize(width: $0.width, height: $0.height)) }
            return DesktopDisplaySource(
                id: disp.displayID,
                displayID: disp.displayID,
                name: info.name,
                frame: disp.frame,
                scaleFactor: info.scale,
                isPrimary: info.isPrimary,
                thumbnail: nsThumb
            )
        }

        let windows: [DesktopWindowSource] = rawWindows.map { win in
            let pid = win.owningApplication?.processID ?? 0
            let appName = win.owningApplication?.applicationName ?? ""
            let bundleID = win.owningApplication?.bundleIdentifier
            let cgThumb = windowThumbnails[win.windowID]
            let nsThumb = cgThumb.map { NSImage(cgImage: $0, size: NSSize(width: $0.width, height: $0.height)) }
            return DesktopWindowSource(
                id: win.windowID,
                windowID: win.windowID,
                title: win.title ?? "",
                appName: appName,
                bundleIdentifier: bundleID,
                processID: pid,
                frame: win.frame,
                appIcon: pid > 0 ? appIcon(for: pid) : nil,
                thumbnail: nsThumb
            )
        }

        return (displays, windows)
    }

    private static func captureDisplayThumbnails(
        displays: [SCDisplay],
        excludingApps: [SCRunningApplication]
    ) async -> [CGDirectDisplayID: CGImage] {
        var results: [CGDirectDisplayID: CGImage] = [:]
        await withTaskGroup(of: (CGDirectDisplayID, CGImage?).self) { group in
            for disp in displays {
                let id = disp.displayID
                let frame = disp.frame
                group.addTask {
                    let filter = SCContentFilter(display: disp, excludingApplications: excludingApps, exceptingWindows: [])
                    let config = SCStreamConfiguration()
                    let size = evenSize(width: frame.width, height: frame.height, maxWidth: 440)
                    config.width = size.0
                    config.height = size.1
                    config.showsCursor = false
                    config.capturesAudio = false
                    config.ignoreShadowsDisplay = false
                    config.pixelFormat = kCVPixelFormatType_32BGRA
                    let img = try? await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
                    return (id, img)
                }
            }
            for await (id, img) in group {
                if let img { results[id] = img }
            }
        }
        return results
    }

    private static func captureWindowThumbnails(windows: [SCWindow]) async -> [CGWindowID: CGImage] {
        var results: [CGWindowID: CGImage] = [:]
        let batchSize = 6
        var index = 0
        while index < windows.count {
            let end = min(windows.count, index + batchSize)
            let slice = windows[index..<end]
            await withTaskGroup(of: (CGWindowID, CGImage?).self) { group in
                for win in slice {
                    let wid = win.windowID
                    let frame = win.frame
                    group.addTask {
                        let filter = SCContentFilter(desktopIndependentWindow: win)
                        let config = SCStreamConfiguration()
                        let size = evenSize(width: frame.width, height: frame.height, maxWidth: 440)
                        config.width = size.0
                        config.height = size.1
                        config.showsCursor = false
                        config.capturesAudio = false
                        config.ignoreShadowsSingleWindow = true
                        config.pixelFormat = kCVPixelFormatType_32BGRA
                        let img = try? await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
                        return (wid, img)
                    }
                }
                for await (wid, img) in group {
                    if let img { results[wid] = img }
                }
            }
            index = end
        }
        return results
    }
}

enum DesktopStillCapture {
    static func captureImage(
        target: DesktopCaptureTarget,
        scale: Int,
        includeWindowShadow: Bool,
        opaqueWindowBackground: Bool,
        includeCursor: Bool,
        preserveExactFrameForCrop: Bool = false
    ) async throws -> CGImage {
        let content: SCShareableContent
        do {
            content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: false)
        } catch {
            if !DesktopSourceDiscovery.hasPermission() {
                throw DesktopCaptureError.permissionDenied
            }
            throw DesktopCaptureError.captureFailed(error.localizedDescription)
        }

        let ownPID = ProcessInfo.processInfo.processIdentifier
        let ownBundleID = Bundle.main.bundleIdentifier
        let ownApps = content.applications.filter { app in
            app.processID == ownPID || (ownBundleID != nil && app.bundleIdentifier == ownBundleID)
        }

        let clampedScale = max(1, min(3, scale))
        let filter: SCContentFilter
        let logicalFrame: CGRect

        switch target {
        case .display(let dispSource):
            guard let liveDisp = content.displays.first(where: { $0.displayID == dispSource.displayID }) else {
                throw DesktopCaptureError.targetUnavailable
            }
            filter = SCContentFilter(display: liveDisp, excludingApplications: ownApps, exceptingWindows: [])
            logicalFrame = liveDisp.frame

        case .window(let winSource):
            guard let liveWin = content.windows.first(where: { $0.windowID == winSource.windowID }) else {
                throw DesktopCaptureError.targetUnavailable
            }
            filter = SCContentFilter(desktopIndependentWindow: liveWin)
            logicalFrame = liveWin.frame
        }

        let filterRect = filter.contentRect
        let effectiveRect = (filterRect.width >= 2 && filterRect.height >= 2) ? filterRect : logicalFrame
        let nativeScale = max(1.0, CGFloat(filter.pointPixelScale))

        let config = SCStreamConfiguration()
        config.captureResolution = .best
        config.preservesAspectRatio = true
        if case .display(let dispSource) = target,
           let csName = CGDisplayCopyColorSpace(dispSource.displayID).name {
            config.colorSpaceName = csName
        } else {
            config.colorSpaceName = CGColorSpace.displayP3
        }

        var pixelW: Int
        var pixelH: Int
        var shouldTrimShadowMargin = false

        switch target {
        case .display(let dispSource):
            let displayMode = CGDisplayCopyDisplayMode(dispSource.displayID)
            if clampedScale == 1 {
                pixelW = Int(max(2, effectiveRect.width).rounded())
                pixelH = Int(max(2, effectiveRect.height).rounded())
            } else if clampedScale == 2 {
                if let displayMode, displayMode.pixelWidth >= Int(effectiveRect.width) && displayMode.pixelHeight >= Int(effectiveRect.height) {
                    pixelW = displayMode.pixelWidth
                    pixelH = displayMode.pixelHeight
                } else {
                    let s = max(2.0, nativeScale)
                    pixelW = Int((max(2, effectiveRect.width) * s).rounded())
                    pixelH = Int((max(2, effectiveRect.height) * s).rounded())
                }
            } else {
                pixelW = min(8192, Int((max(2, effectiveRect.width) * 3.0).rounded()))
                pixelH = min(8192, Int((max(2, effectiveRect.height) * 3.0).rounded()))
            }
            config.scalesToFit = true

        case .window:
            let shouldCaptureNativeUnscaledShadow = includeWindowShadow && !opaqueWindowBackground && !preserveExactFrameForCrop && clampedScale == 2
            if shouldCaptureNativeUnscaledShadow {
                let padPoints: CGFloat = 260
                let s = max(2.0, nativeScale)
                pixelW = min(8192, Int(((max(2, effectiveRect.width) + padPoints) * s).rounded()))
                pixelH = min(8192, Int(((max(2, effectiveRect.height) + padPoints) * s).rounded()))
                config.scalesToFit = false
                shouldTrimShadowMargin = true
            } else {
                let targetScale = CGFloat(clampedScale)
                pixelW = min(8192, Int((max(2, effectiveRect.width) * targetScale).rounded()))
                pixelH = min(8192, Int((max(2, effectiveRect.height) * targetScale).rounded()))
                config.scalesToFit = true
            }
        }

        if pixelW % 2 != 0 { pixelW += 1 }
        if pixelH % 2 != 0 { pixelH += 1 }
        config.width = max(2, pixelW)
        config.height = max(2, pixelH)
        config.showsCursor = includeCursor
        config.capturesAudio = false
        config.ignoreShadowsSingleWindow = !includeWindowShadow
        config.ignoreShadowsDisplay = false
        config.shouldBeOpaque = opaqueWindowBackground
        config.pixelFormat = kCVPixelFormatType_32BGRA

        do {
            let captured = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
            if shouldTrimShadowMargin {
                return trimStrictlyTransparentBorder(captured)
            }
            return captured
        } catch {
            throw DesktopCaptureError.captureFailed(error.localizedDescription)
        }
    }

    private static func trimStrictlyTransparentBorder(_ image: CGImage) -> CGImage {
        let width = image.width
        let height = image.height
        guard width > 4, height > 4 else { return image }

        let bytesPerPixel = 4
        let bytesPerRow = width * bytesPerPixel
        var buffer = [UInt8](repeating: 0, count: bytesPerRow * height)
        let colorSpace = image.colorSpace ?? CGColorSpace(name: CGColorSpace.displayP3) ?? CGColorSpaceCreateDeviceRGB()
        let bitmapInfo = CGImageAlphaInfo.premultipliedLast.rawValue

        guard let ctx = CGContext(
            data: &buffer,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: bytesPerRow,
            space: colorSpace,
            bitmapInfo: bitmapInfo
        ) else {
            return image
        }
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))

        var minX = width
        var maxX = -1
        var minY = height
        var maxY = -1

        buffer.withUnsafeBufferPointer { ptr in
            guard let base = ptr.baseAddress else { return }
            for y in 0..<height {
                let rowOffset = y * bytesPerRow
                var rowHasPixel = false
                for x in 0..<width {
                    if base[rowOffset + x * bytesPerPixel + 3] > 0 {
                        rowHasPixel = true
                        if x < minX { minX = x }
                        if x > maxX { maxX = x }
                    }
                }
                if rowHasPixel {
                    if y < minY { minY = y }
                    if y > maxY { maxY = y }
                }
            }
        }

        guard maxX >= minX, maxY >= minY else { return image }
        if minX == 0 && minY == 0 && maxX == width - 1 && maxY == height - 1 {
            return image
        }

        let cropRect = CGRect(x: minX, y: minY, width: maxX - minX + 1, height: maxY - minY + 1)
        return image.cropping(to: cropRect) ?? image
    }
}

final class DesktopLiveStreamEngine: NSObject, SCStreamOutput, SCStreamDelegate, @unchecked Sendable {
    private let stateLock = NSLock()
    private let sampleQueue = DispatchQueue(label: "com.uishot.desktop.stream", qos: .userInteractive)
    private let audioSampleQueue = DispatchQueue(label: "com.uishot.desktop.audio", qos: .userInitiated)
    private let ciContext = CIContext(options: [
        .useSoftwareRenderer: false,
        .workingColorSpace: CGColorSpace(name: CGColorSpace.displayP3) as Any
    ])

    private var stream: SCStream?
    private var systemAudioWriter: SystemAudioSampleWriter?
    private var currentTarget: DesktopCaptureTarget?
    private var currentLogicalSize: CGSize = CGSize(width: 1280, height: 800)
    private var currentNativeScale: CGFloat = 2.0
    private var onFrame: (@Sendable (CGImage, CGSize) -> Void)?
    private var onStopped: (@Sendable (Error?) -> Void)?
    private var isStopping = false

    func start(
        target: DesktopCaptureTarget,
        maxWidth: Int,
        fps: Int,
        showsCursor: Bool,
        includeWindowShadow: Bool,
        capturesAudio: Bool = false,
        systemAudioOutputURL: URL? = nil,
        onSystemAudioLevel: (@Sendable (Float) -> Void)? = nil,
        onSystemAudioWarning: (@Sendable (String) -> Void)? = nil,
        onFrame: @escaping @Sendable (CGImage, CGSize) -> Void,
        onStopped: @escaping @Sendable (Error?) -> Void
    ) async throws {
        _ = await stop()

        let content: SCShareableContent
        do {
            content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: false)
        } catch {
            if !DesktopSourceDiscovery.hasPermission() {
                throw DesktopCaptureError.permissionDenied
            }
            throw DesktopCaptureError.captureFailed(error.localizedDescription)
        }

        let ownPID = ProcessInfo.processInfo.processIdentifier
        let ownBundleID = Bundle.main.bundleIdentifier
        let ownApps = content.applications.filter { app in
            app.processID == ownPID || (ownBundleID != nil && app.bundleIdentifier == ownBundleID)
        }

        let filter: SCContentFilter
        let logicalSize: CGSize

        switch target {
        case .display(let dispSource):
            guard let liveDisp = content.displays.first(where: { $0.displayID == dispSource.displayID }) else {
                throw DesktopCaptureError.targetUnavailable
            }
            filter = SCContentFilter(display: liveDisp, excludingApplications: ownApps, exceptingWindows: [])
            logicalSize = CGSize(width: max(2, liveDisp.frame.width), height: max(2, liveDisp.frame.height))

        case .window(let winSource):
            guard let liveWin = content.windows.first(where: { $0.windowID == winSource.windowID }) else {
                throw DesktopCaptureError.targetUnavailable
            }
            filter = SCContentFilter(desktopIndependentWindow: liveWin)
            logicalSize = CGSize(width: max(2, liveWin.frame.width), height: max(2, liveWin.frame.height))
        }

        let nativeScale = max(1.0, CGFloat(filter.pointPixelScale))
        stateLock.withLock {
            self.currentNativeScale = nativeScale
        }

        var wantsAudio = capturesAudio && systemAudioOutputURL != nil
        var activeAudioWriter: SystemAudioSampleWriter?
        if wantsAudio, let audioURL = systemAudioOutputURL {
            let writer = SystemAudioSampleWriter()
            do {
                try writer.start(outputURL: audioURL, onLevel: onSystemAudioLevel)
                activeAudioWriter = writer
            } catch {
                wantsAudio = false
                onSystemAudioWarning?("Não foi possível iniciar o áudio do sistema (\(error.localizedDescription)). A gravação continuou sem o som do sistema.")
            }
        }

        let config = makeStreamConfig(
            logicalSize: logicalSize,
            nativeScale: nativeScale,
            maxWidth: maxWidth,
            fps: fps,
            showsCursor: showsCursor,
            includeWindowShadow: includeWindowShadow,
            capturesAudio: wantsAudio
        )

        let newStream = SCStream(filter: filter, configuration: config, delegate: self)
        try newStream.addStreamOutput(self, type: .screen, sampleHandlerQueue: sampleQueue)
        if wantsAudio {
            do {
                try newStream.addStreamOutput(self, type: .audio, sampleHandlerQueue: audioSampleQueue)
            } catch {
                wantsAudio = false
                _ = await activeAudioWriter?.finish()
                activeAudioWriter = nil
                onSystemAudioWarning?("Áudio do sistema indisponível neste dispositivo. A gravação continuou apenas com o vídeo.")
            }
        }

        stateLock.withLock {
            self.stream = newStream
            self.systemAudioWriter = activeAudioWriter
            self.currentTarget = target
            self.currentLogicalSize = logicalSize
            self.onFrame = onFrame
            self.onStopped = onStopped
            self.isStopping = false
        }

        do {
            try await newStream.startCapture()
        } catch {
            let nsErr = error as NSError
            if nsErr.domain == SCStreamErrorDomain && nsErr.code == SCStreamError.userDeclined.rawValue {
                _ = await activeAudioWriter?.finish()
                stateLock.withLock {
                    self.stream = nil
                    self.systemAudioWriter = nil
                    self.onFrame = nil
                    self.onStopped = nil
                }
                throw DesktopCaptureError.permissionDenied
            }

            if wantsAudio {
                _ = await activeAudioWriter?.finish()
                let fallbackConfig = makeStreamConfig(
                    logicalSize: logicalSize,
                    nativeScale: nativeScale,
                    maxWidth: maxWidth,
                    fps: fps,
                    showsCursor: showsCursor,
                    includeWindowShadow: includeWindowShadow,
                    capturesAudio: false
                )
                let fallbackStream = SCStream(filter: filter, configuration: fallbackConfig, delegate: self)
                try fallbackStream.addStreamOutput(self, type: .screen, sampleHandlerQueue: sampleQueue)
                stateLock.withLock {
                    self.stream = fallbackStream
                    self.systemAudioWriter = nil
                    self.currentTarget = target
                    self.currentLogicalSize = logicalSize
                    self.onFrame = onFrame
                    self.onStopped = onStopped
                    self.isStopping = false
                }
                do {
                    try await fallbackStream.startCapture()
                    onSystemAudioWarning?("Não foi possível gravar o áudio do sistema (\(error.localizedDescription)). A gravação continuou sem o som do sistema.")
                    return
                } catch let fallbackError {
                    stateLock.withLock {
                        self.stream = nil
                        self.systemAudioWriter = nil
                        self.onFrame = nil
                        self.onStopped = nil
                    }
                    throw DesktopCaptureError.captureFailed(fallbackError.localizedDescription)
                }
            }

            stateLock.withLock {
                self.stream = nil
                self.systemAudioWriter = nil
                self.onFrame = nil
                self.onStopped = nil
            }
            throw DesktopCaptureError.captureFailed(error.localizedDescription)
        }
    }

    func setSystemAudioMuted(_ muted: Bool) {
        let writer = stateLock.withLock { self.systemAudioWriter }
        writer?.setMuted(muted)
    }

    func update(
        maxWidth: Int,
        fps: Int,
        showsCursor: Bool,
        includeWindowShadow: Bool
    ) async {
        let (activeStream, target, initialLogicalSize, nativeScale) = stateLock.withLock {
            (self.stream, self.currentTarget, self.currentLogicalSize, self.currentNativeScale)
        }
        var logicalSize = initialLogicalSize

        guard let activeStream else { return }
        if let target {
            let refreshed = Self.liveCGFrame(for: target)
            if refreshed.width >= 2 && refreshed.height >= 2 {
                logicalSize = refreshed.size
                stateLock.withLock {
                    self.currentLogicalSize = logicalSize
                }
            }
        }

        let config = makeStreamConfig(
            logicalSize: logicalSize,
            nativeScale: nativeScale,
            maxWidth: maxWidth,
            fps: fps,
            showsCursor: showsCursor,
            includeWindowShadow: includeWindowShadow
        )
        try? await activeStream.updateConfiguration(config)
    }

    @discardableResult
    func stop() async -> URL? {
        let (activeStream, audioWriter) = stateLock.withLock { () -> (SCStream?, SystemAudioSampleWriter?) in
            let s = self.stream
            let w = self.systemAudioWriter
            self.stream = nil
            self.systemAudioWriter = nil
            self.onFrame = nil
            self.onStopped = nil
            self.currentTarget = nil
            self.isStopping = true
            return (s, w)
        }

        if let activeStream {
            try? await activeStream.stopCapture()
        }
        return await audioWriter?.finish()
    }

    private func makeStreamConfig(
        logicalSize: CGSize,
        nativeScale: CGFloat,
        maxWidth: Int,
        fps: Int,
        showsCursor: Bool,
        includeWindowShadow: Bool,
        capturesAudio: Bool = false
    ) -> SCStreamConfiguration {
        let config = SCStreamConfiguration()
        let baseW = max(2, logicalSize.width)
        let baseH = max(2, logicalSize.height)
        let targetMaxW = CGFloat(max(320, maxWidth))
        let scale: CGFloat
        if baseW > targetMaxW {
            scale = targetMaxW / baseW
        } else {
            scale = min(max(2.0, nativeScale), targetMaxW / baseW)
        }
        var outW = Int((baseW * scale).rounded())
        var outH = Int((baseH * scale).rounded())
        if outW % 2 != 0 { outW += 1 }
        if outH % 2 != 0 { outH += 1 }

        config.width = max(2, outW)
        config.height = max(2, outH)
        let clampedFps = max(1, min(60, fps))
        config.minimumFrameInterval = CMTime(value: 1, timescale: CMTimeScale(clampedFps))
        config.pixelFormat = kCVPixelFormatType_32BGRA
        config.captureResolution = .best
        config.colorSpaceName = CGColorSpace.displayP3
        config.preservesAspectRatio = true
        config.showsCursor = showsCursor
        config.capturesAudio = capturesAudio
        config.excludesCurrentProcessAudio = true
        if capturesAudio {
            config.sampleRate = 48_000
            config.channelCount = 2
        }
        config.ignoreShadowsSingleWindow = !includeWindowShadow
        config.ignoreShadowsDisplay = false
        config.queueDepth = 4
        return config
    }

    func stream(_ stream: SCStream, didOutputSampleBuffer sampleBuffer: CMSampleBuffer, of type: SCStreamOutputType) {
        if type == .audio {
            let writer = stateLock.withLock { self.systemAudioWriter }
            writer?.append(sampleBuffer)
            return
        }
        guard type == .screen else { return }
        guard CMSampleBufferIsValid(sampleBuffer) else { return }

        if let attachments = CMSampleBufferGetSampleAttachmentsArray(sampleBuffer, createIfNecessary: false) as? [[SCStreamFrameInfo: Any]],
           let first = attachments.first,
           let statusRaw = first[.status] as? Int,
           let status = SCFrameStatus(rawValue: statusRaw),
           status != .complete {
            return
        }

        guard let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        let ciImage = CIImage(cvPixelBuffer: pixelBuffer)
        let extent = ciImage.extent
        guard extent.width > 1, extent.height > 1 else { return }
        guard let cgImage = ciContext.createCGImage(ciImage, from: extent) else { return }

        stateLock.lock()
        let callback = self.onFrame
        let size = self.currentLogicalSize
        stateLock.unlock()

        callback?(cgImage, size)
    }

    func stream(_ stream: SCStream, didStopWithError error: Error) {
        stateLock.lock()
        let stopping = self.isStopping
        let callback = self.onStopped
        if !stopping {
            self.stream = nil
            self.onFrame = nil
            self.onStopped = nil
            self.currentTarget = nil
        }
        stateLock.unlock()

        if !stopping {
            callback?(error)
        }
    }

    static func liveCGFrame(for target: DesktopCaptureTarget) -> CGRect {
        switch target {
        case .display(let d):
            let bounds = CGDisplayBounds(d.displayID)
            return bounds.isEmpty ? d.frame : bounds
        case .window(let w):
            if let list = CGWindowListCopyWindowInfo([.optionIncludingWindow], w.windowID) as? [[String: Any]],
               let info = list.first,
               let boundsDict = info[kCGWindowBounds as String] as? NSDictionary,
               let rect = CGRect(dictionaryRepresentation: boundsDict) {
                return rect
            }
            return w.frame
        }
    }

    nonisolated static func encodeJPEG(_ cgImage: CGImage, quality: Int) -> Data? {
        let data = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(data, UTType.jpeg.identifier as CFString, 1, nil) else {
            return nil
        }
        let clamped = max(0.1, min(1.0, Double(quality) / 100.0))
        let props: [CFString: Any] = [
            kCGImageDestinationLossyCompressionQuality: clamped
        ]
        CGImageDestinationAddImage(dest, cgImage, props as CFDictionary)
        guard CGImageDestinationFinalize(dest) else { return nil }
        return data as Data
    }

    nonisolated static func encodePNG(_ cgImage: CGImage) -> Data? {
        let data = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil) else {
            return nil
        }
        CGImageDestinationAddImage(dest, cgImage, nil)
        guard CGImageDestinationFinalize(dest) else { return nil }
        return data as Data
    }

    nonisolated static func encodeThumbnailJPEG(_ cgImage: CGImage, maxWidth: Int = 560) -> Data? {
        let srcW = cgImage.width
        let srcH = cgImage.height
        guard srcW > 0, srcH > 0 else { return nil }

        let targetImage: CGImage
        if srcW > maxWidth {
            let ratio = CGFloat(maxWidth) / CGFloat(srcW)
            let dstW = max(2, Int((CGFloat(srcW) * ratio).rounded()))
            let dstH = max(2, Int((CGFloat(srcH) * ratio).rounded()))
            guard let colorSpace = CGColorSpace(name: CGColorSpace.displayP3) ?? CGColorSpace(name: CGColorSpace.sRGB),
                  let ctx = CGContext(
                    data: nil,
                    width: dstW,
                    height: dstH,
                    bitsPerComponent: 8,
                    bytesPerRow: 0,
                    space: colorSpace,
                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
                  ) else {
                return encodeJPEG(cgImage, quality: 82)
            }
            ctx.interpolationQuality = .high
            ctx.draw(cgImage, in: CGRect(x: 0, y: 0, width: dstW, height: dstH))
            targetImage = ctx.makeImage() ?? cgImage
        } else {
            targetImage = cgImage
        }
        return encodeJPEG(targetImage, quality: 82)
    }
}
