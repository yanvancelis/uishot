import CoreGraphics
import Foundation
import XCTest

@testable import UishotApp

final class PointerColorUtilsTests: XCTestCase {
    func testNormalizeHexAcceptsSixAndThreeDigitForms() {
        XCTAssertEqual(PointerColorUtils.normalizeHex("#ff6543"), "#FF6543")
        XCTAssertEqual(PointerColorUtils.normalizeHex("ff6543"), "#FF6543")
        XCTAssertEqual(PointerColorUtils.normalizeHex("  #0a84ff \n"), "#0A84FF")
        XCTAssertEqual(PointerColorUtils.normalizeHex("f60"), "#FF6600")
    }

    func testNormalizeHexRejectsInvalidInput() {
        XCTAssertNil(PointerColorUtils.normalizeHex(""))
        XCTAssertNil(PointerColorUtils.normalizeHex("12"))
        XCTAssertNil(PointerColorUtils.normalizeHex("#12345"))
        XCTAssertNil(PointerColorUtils.normalizeHex("GGGGGG"))
        XCTAssertNil(PointerColorUtils.normalizeHex("xyz"))
    }

    func testCuratedSwatchesAreAllValidAndNormalized() {
        for swatch in PointerColorUtils.curatedSwatches {
            XCTAssertEqual(PointerColorUtils.normalizeHex(swatch), swatch)
        }
    }

    func testRgbConversion() {
        let blue = PointerColorUtils.rgb(from: "#0A84FF")
        XCTAssertEqual(blue.r, 10.0 / 255.0, accuracy: 0.0001)
        XCTAssertEqual(blue.g, 132.0 / 255.0, accuracy: 0.0001)
        XCTAssertEqual(blue.b, 1.0, accuracy: 0.0001)

        let black = PointerColorUtils.rgb(from: "#000000")
        XCTAssertEqual(black.r, 0, accuracy: 0.0001)
        XCTAssertEqual(black.g, 0, accuracy: 0.0001)
        XCTAssertEqual(black.b, 0, accuracy: 0.0001)
    }

    func testRgbFallsBackToBrandColorForInvalidHex() {
        let fallback = PointerColorUtils.rgb(from: "não é cor")
        XCTAssertEqual(fallback.r, 1.0, accuracy: 0.0001)
        XCTAssertEqual(fallback.g, 101.0 / 255.0, accuracy: 0.0001)
        XCTAssertEqual(fallback.b, 67.0 / 255.0, accuracy: 0.0001)
    }

    func testContrastingTextColorPicksReadableColor() throws {
        let onWhite = try XCTUnwrap(PointerColorUtils.contrastingTextColor(for: "#FFFFFF").components)
        XCTAssertLessThan(onWhite[0], 0.2, "fundo claro deve usar texto escuro")

        let onBlack = try XCTUnwrap(PointerColorUtils.contrastingTextColor(for: "#111827").components)
        XCTAssertEqual(onBlack[0], 1.0, accuracy: 0.0001, "fundo escuro deve usar texto branco")
    }
}

final class RecordingQualityTests: XCTestCase {
    func testQualityTableIsConsistent() {
        for quality in RecordingQuality.allCases {
            XCTAssertGreaterThan(quality.targetFps, 0)
            XCTAssertGreaterThan(quality.maxBufferedFrames, 0)
            // O intervalo mínimo entre frames precisa acompanhar o FPS alvo.
            XCTAssertEqual(quality.minFrameInterval * Double(quality.targetFps), 1.0, accuracy: 0.02, "\(quality)")
        }
    }

    func testQualityIsMonotonicFromWebToUltra() {
        let all: [RecordingQuality] = [.web, .high, .ultra]
        XCTAssertEqual(RecordingQuality.allCases, all)
        for (lower, higher) in zip(all, all.dropFirst()) {
            XCTAssertLessThanOrEqual(lower.scale, higher.scale)
            XCTAssertLessThan(lower.targetFps, higher.targetFps)
            XCTAssertLessThan(lower.jpegQuality, higher.jpegQuality)
            XCTAssertGreaterThan(lower.minFrameInterval, higher.minFrameInterval)
            XCTAssertLessThan(lower.maxBufferedFrames, higher.maxBufferedFrames)
        }
    }

    func testDefaultExportPresetPerQuality() {
        XCTAssertEqual(RecordingQuality.web.defaultExportPreset, .web)
        XCTAssertEqual(RecordingQuality.high.defaultExportPreset, .retina)
        XCTAssertEqual(RecordingQuality.ultra.defaultExportPreset, .ultra)
    }
}

final class FlowExportPresetTests: XCTestCase {
    func testPresetsGrowInSizeAndBitrate() {
        let presets = FlowExportPreset.allCases
        XCTAssertEqual(presets, [.web, .social, .retina, .youtube, .ultra])
        for (lower, higher) in zip(presets, presets.dropFirst()) {
            XCTAssertLessThan(lower.mp4MaxWidth, higher.mp4MaxWidth)
            XCTAssertLessThan(lower.mp4Bitrate, higher.mp4Bitrate)
            XCTAssertLessThanOrEqual(lower.mp4Fps, higher.mp4Fps)
            XCTAssertLessThan(lower.gifMaxWidth, higher.gifMaxWidth)
            XCTAssertLessThanOrEqual(lower.gifFps, higher.gifFps)
        }
    }

    func testOnlyUltraDisablesWebOptimizationByDefault() {
        for preset in FlowExportPreset.allCases {
            XCTAssertEqual(preset.defaultOptimizeForWeb, preset != .ultra, "\(preset)")
        }
    }

    func testPresetDecodingFallsBackToRetinaForUnknownValues() throws {
        let decoder = JSONDecoder()
        XCTAssertEqual(try decoder.decode(FlowExportPreset.self, from: Data("\"youtube\"".utf8)), .youtube)
        XCTAssertEqual(try decoder.decode(FlowExportPreset.self, from: Data("\"preset-do-futuro\"".utf8)), .retina)
    }

    func testPresetEncodesAsRawValue() throws {
        let data = try JSONEncoder().encode(FlowExportPreset.social)
        XCTAssertEqual(String(data: data, encoding: .utf8), "\"social\"")
    }

    func testCodecBitrateFactorAndExportOptionsDefaults() {
        XCTAssertEqual(FlowVideoCodec.h264.bitrateFactor, 1.0)
        XCTAssertLessThan(FlowVideoCodec.hevc.bitrateFactor, FlowVideoCodec.h264.bitrateFactor)

        let options = FlowExportOptions()
        XCTAssertEqual(options.codec, .h264)
        XCTAssertTrue(options.optimizeForWeb)
        XCTAssertNil(options.customMaxWidth)
        XCTAssertNil(options.customFps)
    }

    func testExportFormatsExposeExpectedFileExtensions() {
        XCTAssertEqual(FlowExportFormat.allCases.map(\.fileExtension), ["mp4", "gif", "zip"])
        XCTAssertEqual(ExportedMediaKind.gif.fileExtension, "gif")
        XCTAssertEqual(ExportedMediaKind.mp4.fileExtension, "mp4")
        XCTAssertEqual(ExportedMediaKind.gif.badgeLabel, "GIF")
        XCTAssertEqual(ExportedMediaKind.mp4.badgeLabel, "MP4")
    }

    func testGifOptionsRawValues() {
        XCTAssertEqual(GifResolution.allCases.map(\.rawValue), [720, 960, 1280])
        XCTAssertEqual(GifFrameRate.allCases.map(\.rawValue), [12, 15, 20])
        XCTAssertEqual(GifResolution.w960.label, "960px")
        XCTAssertEqual(GifFrameRate.fps15.label, "15 fps")
    }

    func testPointerConfigCodableRoundTrip() throws {
        var config = PointerConfig()
        config.style = .circle
        config.hexColor = "#0A84FF"
        config.badgeText = "demo"
        config.size = .large
        config.showClickRipple = false

        let data = try JSONEncoder().encode(config)
        XCTAssertEqual(try JSONDecoder().decode(PointerConfig.self, from: data), config)
    }
}

final class TimelineSegmentTests: XCTestCase {
    func testCropRectClampingKeepsRectInsideUnitSquare() {
        XCTAssertFalse(NormalizedCropRect.full.isCropped)
        XCTAssertTrue(NormalizedCropRect(x: 0.01, y: 0, width: 1, height: 1).isCropped)
        XCTAssertTrue(NormalizedCropRect(x: 0, y: 0, width: 0.5, height: 1).isCropped)

        let tiny = NormalizedCropRect(x: 0, y: 0, width: 0.05, height: 0.05).clamped
        XCTAssertEqual(tiny.width, 0.2, accuracy: 0.0001)
        XCTAssertEqual(tiny.height, 0.2, accuracy: 0.0001)

        let overflow = NormalizedCropRect(x: 0.9, y: -0.5, width: 0.5, height: 2.0).clamped
        XCTAssertEqual(overflow.x, 0.5, accuracy: 0.0001)
        XCTAssertEqual(overflow.y, 0.0, accuracy: 0.0001)
        XCTAssertEqual(overflow.width, 0.5, accuracy: 0.0001)
        XCTAssertEqual(overflow.height, 1.0, accuracy: 0.0001)
        XCTAssertEqual(overflow.cgRect, CGRect(x: 0.5, y: 0, width: 0.5, height: 1))
    }

    func testSegmentDurationAndVisualEdits() {
        var segment = TimelineSegment(id: UUID(), start: 1, end: 4)
        XCTAssertEqual(segment.duration, 3, accuracy: 0.0001)
        XCTAssertFalse(segment.hasVisualEdits)

        segment.captionText = "   "
        XCTAssertFalse(segment.hasVisualEdits, "legenda em branco não conta como edição")
        segment.captionText = "Olá"
        XCTAssertTrue(segment.hasVisualEdits)

        segment.captionText = ""
        segment.zoomScale = 1.5
        XCTAssertTrue(segment.hasVisualEdits)

        let inverted = TimelineSegment(id: UUID(), start: 5, end: 2)
        XCTAssertEqual(inverted.duration, 0)
    }

    func testCopyVisualPropertiesKeepsIdentityAndRange() {
        let source = TimelineSegment(
            id: UUID(),
            start: 0,
            end: 1,
            crop: NormalizedCropRect(x: 0.1, y: 0.1, width: 0.5, height: 0.5),
            zoomScale: 2.0,
            zoomFocusX: 0.2,
            zoomFocusY: 0.8,
            captionText: "Legenda",
            captionPosition: .top
        )
        let target = TimelineSegment(id: UUID(), start: 5, end: 9)
        let copy = target.copyVisualProperties(from: source)

        XCTAssertEqual(copy.id, target.id)
        XCTAssertEqual(copy.start, 5)
        XCTAssertEqual(copy.end, 9)
        XCTAssertEqual(copy.crop, source.crop)
        XCTAssertEqual(copy.zoomScale, 2.0)
        XCTAssertEqual(copy.zoomFocusX, 0.2)
        XCTAssertEqual(copy.zoomFocusY, 0.8)
        XCTAssertEqual(copy.captionText, "Legenda")
        XCTAssertEqual(copy.captionPosition, .top)
    }
}

final class FlowTimelineMapperTests: XCTestCase {
    func testSegmentLookupPrefersContainingThenNearestStart() {
        let a = TimelineSegment(id: UUID(), start: 0, end: 2)
        let b = TimelineSegment(id: UUID(), start: 5, end: 7)

        XCTAssertNil(FlowTimelineMapper.segment(at: 1, in: []))
        XCTAssertEqual(FlowTimelineMapper.segment(at: 1, in: [a, b])?.id, a.id)
        XCTAssertEqual(FlowTimelineMapper.segment(at: 6, in: [a, b])?.id, b.id)
        XCTAssertEqual(FlowTimelineMapper.segment(at: 3, in: [a, b])?.id, b.id, "no vão, escolhe o início mais próximo")
    }

    func testNormalizedSegmentsDefaultsToWholeClip() {
        XCTAssertEqual(
            FlowTimelineMapper.normalizedSegments(keptSegments: nil, trimRange: nil, fullDuration: 10),
            [0...10]
        )
        XCTAssertEqual(
            FlowTimelineMapper.normalizedSegments(keptSegments: [], trimRange: nil, fullDuration: 10),
            [0...10]
        )
    }

    func testNormalizedSegmentsClampsSortsAndDropsTinyRanges() {
        let result = FlowTimelineMapper.normalizedSegments(
            keptSegments: [5...20, -1...2, 3...3.01],
            trimRange: nil,
            fullDuration: 10
        )
        XCTAssertEqual(result, [0...2, 5...10])
    }

    func testNormalizedSegmentsFallsBackToTrimRange() {
        XCTAssertEqual(
            FlowTimelineMapper.normalizedSegments(keptSegments: nil, trimRange: 2...4, fullDuration: 10),
            [2...4]
        )
        // Todos os trechos minúsculos: ignora `keptSegments` e usa o trim.
        XCTAssertEqual(
            FlowTimelineMapper.normalizedSegments(keptSegments: [1...1.01], trimRange: 2...4, fullDuration: 10),
            [2...4]
        )
    }

    func testNormalizedSegmentsEnforcesMinimumClipLength() {
        XCTAssertEqual(
            FlowTimelineMapper.normalizedSegments(keptSegments: nil, trimRange: nil, fullDuration: 0),
            [0...0.3]
        )
    }

    func testTotalOutputDurationAccountsForSpeed() {
        let segments: [ClosedRange<TimeInterval>] = [0...2, 5...7]
        XCTAssertEqual(FlowTimelineMapper.totalOutputDuration(segments: segments, speed: 1), 4, accuracy: 0.0001)
        XCTAssertEqual(FlowTimelineMapper.totalOutputDuration(segments: segments, speed: 2), 2, accuracy: 0.0001)
        XCTAssertEqual(FlowTimelineMapper.totalOutputDuration(segments: segments, speed: 100), 1, accuracy: 0.0001, "velocidade limitada a 4x")
        XCTAssertEqual(FlowTimelineMapper.totalOutputDuration(segments: segments, speed: 0.01), 16, accuracy: 0.0001, "velocidade limitada a 0.25x")
        XCTAssertEqual(FlowTimelineMapper.totalOutputDuration(segments: [], speed: 1), 0.2, accuracy: 0.0001)
    }

    func testSourceTimeSkipsRemovedGaps() {
        let segments: [ClosedRange<TimeInterval>] = [0...2, 5...7]
        XCTAssertEqual(FlowTimelineMapper.sourceTime(forOutputTime: 1, segments: segments, speed: 1), 1, accuracy: 0.0001)
        XCTAssertEqual(FlowTimelineMapper.sourceTime(forOutputTime: 3, segments: segments, speed: 1), 6, accuracy: 0.0001)
        XCTAssertEqual(FlowTimelineMapper.sourceTime(forOutputTime: 100, segments: segments, speed: 1), 7, accuracy: 0.0001)
        XCTAssertEqual(FlowTimelineMapper.sourceTime(forOutputTime: 1, segments: segments, speed: 2), 2, accuracy: 0.0001)
        XCTAssertEqual(FlowTimelineMapper.sourceTime(forOutputTime: -5, segments: segments, speed: 1), 0, accuracy: 0.0001)
        XCTAssertEqual(FlowTimelineMapper.sourceTime(forOutputTime: 1.5, segments: [], speed: 1), 1.5, accuracy: 0.0001)
    }
}

final class RecordedFlowSessionTests: XCTestCase {
    private func makeSession(
        cursorSamples: [RecordedCursorSample] = [],
        pageTimestamps: [TimeInterval] = [],
        cameraTimestamps: [TimeInterval] = [],
        clicks: [RecordedClickEvent] = []
    ) -> RecordedFlowSession {
        RecordedFlowSession(
            startedAt: TestFixtures.fixedDate,
            duration: 10,
            cssSize: CGSize(width: 200, height: 100),
            baseUrl: "https://example.com",
            theme: "light",
            presetId: "desktop-app",
            pageColors: [],
            audioURL: nil,
            transcript: [],
            pageFrames: pageTimestamps.map {
                RecordedPageFrame(timestamp: $0, jpegData: Data(), cssSize: CGSize(width: 200, height: 100))
            },
            cameraFrames: cameraTimestamps.map { RecordedCameraFrame(timestamp: $0, jpegData: Data()) },
            cursorSamples: cursorSamples,
            clickEvents: clicks,
            steps: []
        )
    }

    func testCursorDefaultsToHiddenCenterWithoutSamples() {
        let cursor = makeSession().interpolatedCursor(at: 3)
        XCTAssertEqual(cursor.point, CGPoint(x: 100, y: 50))
        XCTAssertFalse(cursor.isVisible)
        XCTAssertFalse(cursor.isPressed)
    }

    func testCursorInterpolatesLinearlyAndClampsAtEnds() {
        let session = makeSession(cursorSamples: [
            RecordedCursorSample(timestamp: 0, cssPoint: CGPoint(x: 0, y: 0), isVisible: true, isPressed: false),
            RecordedCursorSample(timestamp: 1, cssPoint: CGPoint(x: 100, y: 50), isVisible: true, isPressed: true),
        ])

        let mid = session.interpolatedCursor(at: 0.5)
        XCTAssertEqual(mid.point.x, 50, accuracy: 0.001)
        XCTAssertEqual(mid.point.y, 25, accuracy: 0.001)
        XCTAssertTrue(mid.isVisible)
        XCTAssertTrue(mid.isPressed)

        XCTAssertEqual(session.interpolatedCursor(at: -3).point, CGPoint(x: 0, y: 0))
        XCTAssertEqual(session.interpolatedCursor(at: 99).point, CGPoint(x: 100, y: 50))
    }

    func testCursorStaysHiddenBetweenTwoInvisibleSamples() {
        let session = makeSession(cursorSamples: [
            RecordedCursorSample(timestamp: 0, cssPoint: CGPoint(x: 0, y: 0), isVisible: false, isPressed: false),
            RecordedCursorSample(timestamp: 1, cssPoint: CGPoint(x: 10, y: 10), isVisible: false, isPressed: true),
        ])
        let cursor = session.interpolatedCursor(at: 0.5)
        XCTAssertFalse(cursor.isVisible)
        XCTAssertFalse(cursor.isPressed)
        XCTAssertEqual(cursor.point, CGPoint(x: 10, y: 10))
    }

    func testCursorBinarySearchPicksCorrectBracketWithManySamples() {
        let samples = (0...10).map {
            RecordedCursorSample(
                timestamp: TimeInterval($0),
                cssPoint: CGPoint(x: Double($0) * 10, y: 0),
                isVisible: true,
                isPressed: false
            )
        }
        let cursor = makeSession(cursorSamples: samples).interpolatedCursor(at: 6.25)
        XCTAssertEqual(cursor.point.x, 62.5, accuracy: 0.001)
    }

    func testPageFrameLookupReturnsLatestFrameNotAfterTimestamp() throws {
        let session = makeSession(pageTimestamps: [0, 1, 2])
        XCTAssertNil(makeSession().pageFrame(at: 1))
        XCTAssertEqual(try XCTUnwrap(session.pageFrame(at: 1.5)).timestamp, 1)
        XCTAssertEqual(try XCTUnwrap(session.pageFrame(at: 2)).timestamp, 2)
        XCTAssertEqual(try XCTUnwrap(session.pageFrame(at: 50)).timestamp, 2)
        XCTAssertEqual(try XCTUnwrap(session.pageFrame(at: -1)).timestamp, 0)
    }

    func testCameraFrameLookupHonorsToleranceWindow() throws {
        let session = makeSession(cameraTimestamps: [0, 2])
        XCTAssertNil(makeSession().cameraFrame(at: 0))
        XCTAssertEqual(try XCTUnwrap(session.cameraFrame(at: 0.5)).timestamp, 0)
        XCTAssertNil(session.cameraFrame(at: 1.0), "mais de 0.8s do frame mais próximo anterior")
        XCTAssertEqual(try XCTUnwrap(session.cameraFrame(at: 2.5)).timestamp, 2)
    }

    func testClickRipplesAreActiveOnlyDuringTheirWindow() {
        let session = makeSession(clicks: [RecordedClickEvent(timestamp: 1.0, cssPoint: CGPoint(x: 7, y: 9))])

        XCTAssertTrue(session.activeClickRipples(at: 0.9).isEmpty)
        XCTAssertTrue(session.activeClickRipples(at: 1.5).isEmpty)

        let active = session.activeClickRipples(at: 1.225)
        XCTAssertEqual(active.count, 1)
        XCTAssertEqual(active[0].point, CGPoint(x: 7, y: 9))
        XCTAssertEqual(active[0].progress, 0.5, accuracy: 0.001)
    }
}
