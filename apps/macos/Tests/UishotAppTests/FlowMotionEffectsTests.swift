import CoreGraphics
import Foundation
import XCTest

@testable import UishotApp

final class CursorSmootherTests: XCTestCase {
    func testOffModeMatchesLinearInterpolationExactly() {
        let samples = [
            RecordedCursorSample(timestamp: 0, cssPoint: CGPoint(x: 0, y: 0), isVisible: true, isPressed: false),
            RecordedCursorSample(timestamp: 1, cssPoint: CGPoint(x: 100, y: 50), isVisible: true, isPressed: true),
        ]
        let linear = CursorSmoother.linearSample(at: 0.35, in: samples, fallbackCenter: .zero)
        let smoothedOff = CursorSmoother.sample(
            at: 0.35,
            samples: samples,
            strength: .off,
            fallbackCenter: .zero
        )
        XCTAssertEqual(smoothedOff.point.x, linear.point.x, accuracy: 0.0001)
        XCTAssertEqual(smoothedOff.point.y, linear.point.y, accuracy: 0.0001)
        XCTAssertEqual(smoothedOff.isVisible, linear.isVisible)
        XCTAssertEqual(smoothedOff.isPressed, linear.isPressed)
    }

    func testStationaryCursorDoesNotDrift() {
        let samples = [
            RecordedCursorSample(timestamp: 0, cssPoint: CGPoint(x: 42, y: 84), isVisible: true, isPressed: false),
            RecordedCursorSample(timestamp: 2, cssPoint: CGPoint(x: 42, y: 84), isVisible: true, isPressed: false),
        ]
        for strength in CursorSmoothingStrength.allCases {
            let track = CursorSmoother.buildTrack(samples: samples, strength: strength)
            for t in stride(from: 0.0, through: 2.0, by: 0.2) {
                let p = track.sample(at: t, fallbackCenter: .zero).point
                XCTAssertEqual(p.x, 42, accuracy: 0.0001)
                XCTAssertEqual(p.y, 84, accuracy: 0.0001)
            }
        }
    }

    func testHigherStrengthReducesHighFrequencyJitterPathLength() {
        let samples: [RecordedCursorSample] = (0...60).map { i in
            let t = Double(i) / 30.0
            let jitter = (i % 2 == 0 ? 12.0 : -12.0)
            return RecordedCursorSample(
                timestamp: t,
                cssPoint: CGPoint(x: Double(i) * 5.0, y: 100.0 + jitter),
                isVisible: true,
                isPressed: false
            )
        }

        func pathLength(for strength: CursorSmoothingStrength) -> Double {
            let track = CursorSmoother.buildTrack(samples: samples, strength: strength)
            var total = 0.0
            var prev = track.sample(at: 0, fallbackCenter: .zero).point
            for step in 1...120 {
                let t = Double(step) / 60.0
                let cur = track.sample(at: t, fallbackCenter: .zero).point
                total += hypot(Double(cur.x - prev.x), Double(cur.y - prev.y))
                prev = cur
            }
            return total
        }

        let lenOff = pathLength(for: .off)
        let lenLow = pathLength(for: .low)
        let lenMed = pathLength(for: .medium)
        let lenHigh = pathLength(for: .high)

        XCTAssertGreaterThan(lenOff, lenLow)
        XCTAssertGreaterThan(lenLow, lenMed)
        XCTAssertGreaterThan(lenMed, lenHigh)
    }

    func testStepResponseHasNoOvershoot() {
        let samples = [
            RecordedCursorSample(timestamp: 0.0, cssPoint: CGPoint(x: 0, y: 0), isVisible: true, isPressed: false),
            RecordedCursorSample(timestamp: 0.01, cssPoint: CGPoint(x: 200, y: 0), isVisible: true, isPressed: false),
            RecordedCursorSample(timestamp: 1.5, cssPoint: CGPoint(x: 200, y: 0), isVisible: true, isPressed: false),
        ]
        let track = CursorSmoother.buildTrack(samples: samples, strength: .medium)
        var maxX = 0.0
        for step in 0...90 {
            let t = Double(step) / 60.0
            let x = Double(track.sample(at: t, fallbackCenter: .zero).point.x)
            maxX = max(maxX, x)
            XCTAssertLessThanOrEqual(x, 200.01, "mola criticamente amortecida não deve ultrapassar o alvo")
        }
        XCTAssertGreaterThan(maxX, 199.0, "deve convergir ao alvo")
    }

    func testReappearingCursorSnapsInsteadOfDragging() {
        let samples = [
            RecordedCursorSample(timestamp: 0.0, cssPoint: CGPoint(x: 10, y: 10), isVisible: true, isPressed: false),
            RecordedCursorSample(timestamp: 0.2, cssPoint: CGPoint(x: 10, y: 10), isVisible: false, isPressed: false),
            RecordedCursorSample(timestamp: 0.5, cssPoint: CGPoint(x: 500, y: 400), isVisible: true, isPressed: false),
            RecordedCursorSample(timestamp: 0.8, cssPoint: CGPoint(x: 500, y: 400), isVisible: true, isPressed: false),
        ]
        let track = CursorSmoother.buildTrack(samples: samples, strength: .high)
        let reappeared = track.sample(at: 0.52, fallbackCenter: .zero)
        XCTAssertTrue(reappeared.isVisible)
        XCTAssertEqual(reappeared.point.x, 500, accuracy: 0.5)
        XCTAssertEqual(reappeared.point.y, 400, accuracy: 0.5)
    }

    func testPointerConfigDecodesLegacyJSONWithSmoothingOff() throws {
        let legacyJSON = """
        {"style":"agent","hexColor":"#FF6543","badgeText":"demo","size":"medium","showClickRipple":true}
        """
        let decoded = try JSONDecoder().decode(PointerConfig.self, from: Data(legacyJSON.utf8))
        XCTAssertEqual(decoded.cursorSmoothing, .off)
    }
}

final class AutoZoomTests: XCTestCase {
    private let cssSize = CGSize(width: 1000, height: 500)

    func testZeroClicksProduceNoSegments() {
        let segments = AutoZoomGenerator.generate(clicks: [], cssSize: cssSize, duration: 10)
        XCTAssertTrue(segments.isEmpty)
    }

    func testSingleClickClampsToSessionBoundsAndRespectsConfig() {
        var config = AutoZoomConfig()
        config.zoomScale = 2.2
        config.leadIn = 0.5
        config.holdAfter = 1.0

        let early = AutoZoomGenerator.generate(
            clicks: [RecordedClickEvent(timestamp: 0.1, cssPoint: CGPoint(x: 250, y: 125))],
            cssSize: cssSize,
            duration: 5.0,
            config: config,
            acceptedByDefault: false
        )
        XCTAssertEqual(early.count, 1)
        XCTAssertEqual(early[0].start, 0.0, accuracy: 0.0001)
        XCTAssertEqual(early[0].end, 1.1, accuracy: 0.0001)
        XCTAssertEqual(early[0].zoomScale, 2.2, accuracy: 0.0001)
        XCTAssertEqual(early[0].focusX, 0.25, accuracy: 0.0001)
        XCTAssertEqual(early[0].focusY, 0.25, accuracy: 0.0001)
        XCTAssertFalse(early[0].isAccepted)
        XCTAssertEqual(early[0].clickCount, 1)
    }

    func testNearbyClicksMergeAndDistantClicksSplitWithoutOverlap() {
        var config = AutoZoomConfig()
        config.mergeWindow = 1.5
        config.leadIn = 0.4
        config.holdAfter = 1.0

        let clicks = [
            RecordedClickEvent(timestamp: 1.0, cssPoint: CGPoint(x: 100, y: 100)),
            RecordedClickEvent(timestamp: 2.0, cssPoint: CGPoint(x: 500, y: 250)),
            RecordedClickEvent(timestamp: 4.2, cssPoint: CGPoint(x: 900, y: 400)),
        ]

        let segments = AutoZoomGenerator.generate(
            clicks: clicks,
            cssSize: cssSize,
            duration: 8.0,
            config: config,
            acceptedByDefault: true
        )
        XCTAssertEqual(segments.count, 2)
        XCTAssertEqual(segments[0].clickCount, 2)
        XCTAssertEqual(segments[0].waypoints.count, 2)
        XCTAssertEqual(segments[1].clickCount, 1)
        XCTAssertTrue(segments[0].isAccepted)
        XCTAssertLessThanOrEqual(segments[0].end, segments[1].start + 0.0001, "segmentos não devem se sobrepor")
    }

    func testEvaluatorEaseInHoldPanEaseOutAndIgnoresUnaccepted() throws {
        XCTAssertEqual(AutoZoomEvaluator.smootherstep(0), 0, accuracy: 0.0001)
        XCTAssertEqual(AutoZoomEvaluator.smootherstep(0.5), 0.5, accuracy: 0.0001)
        XCTAssertEqual(AutoZoomEvaluator.smootherstep(1), 1, accuracy: 0.0001)

        var seg = AutoZoomSegment(
            start: 1.0,
            end: 4.0,
            zoomScale: 2.0,
            focusX: 0.5,
            focusY: 0.5,
            easeInDuration: 0.5,
            easeOutDuration: 0.5,
            isAccepted: false,
            clickCount: 2,
            waypoints: [
                AutoZoomWaypoint(timestamp: 1.5, focusX: 0.2, focusY: 0.2),
                AutoZoomWaypoint(timestamp: 3.5, focusX: 0.8, focusY: 0.8),
            ]
        )

        XCTAssertNil(AutoZoomEvaluator.evaluate(at: 2.5, segments: [seg]))

        seg.isAccepted = true
        let atStart = try XCTUnwrap(AutoZoomEvaluator.evaluate(at: 1.0, segments: [seg]))
        XCTAssertEqual(atStart.zoomScale, 1.0, accuracy: 0.0001)

        let duringEaseIn = try XCTUnwrap(AutoZoomEvaluator.evaluate(at: 1.25, segments: [seg]))
        XCTAssertEqual(duringEaseIn.zoomScale, 1.5, accuracy: 0.0001)

        let atMid = try XCTUnwrap(AutoZoomEvaluator.evaluate(at: 2.5, segments: [seg]))
        XCTAssertEqual(atMid.zoomScale, 2.0, accuracy: 0.0001)
        XCTAssertEqual(atMid.focusX, 0.5, accuracy: 0.0001)
        XCTAssertEqual(atMid.focusY, 0.5, accuracy: 0.0001)

        let atEnd = try XCTUnwrap(AutoZoomEvaluator.evaluate(at: 4.0, segments: [seg]))
        XCTAssertEqual(atEnd.zoomScale, 1.0, accuracy: 0.0001)
    }

    func testManualZoomTakesPrecedenceOverAutoZoom() {
        let autoSeg = AutoZoomSegment(
            start: 0.0,
            end: 5.0,
            zoomScale: 2.0,
            focusX: 0.8,
            focusY: 0.8,
            isAccepted: true
        )
        let neutralTimelineSeg = TimelineSegment(id: UUID(), start: 0, end: 5, zoomScale: 1.0)
        let autoRect = SegmentFrameRenderer.visibleNormalizedRect(
            for: neutralTimelineSeg,
            autoZoomSegments: [autoSeg],
            at: 2.5
        )
        XCTAssertEqual(autoRect.width, 0.5, accuracy: 0.001)
        XCTAssertEqual(autoRect.maxX, 1.0, accuracy: 0.001)

        let manualTimelineSeg = TimelineSegment(
            id: UUID(),
            start: 0,
            end: 5,
            zoomScale: 2.5,
            zoomFocusX: 0.2,
            zoomFocusY: 0.2
        )
        let manualRect = SegmentFrameRenderer.visibleNormalizedRect(
            for: manualTimelineSeg,
            autoZoomSegments: [autoSeg],
            at: 2.5
        )
        XCTAssertEqual(manualRect.width, 0.4, accuracy: 0.001)
        XCTAssertEqual(manualRect.minX, 0.0, accuracy: 0.001)
    }
}
