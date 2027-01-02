import Foundation
import XCTest

@testable import QuickAccessKit

final class CaptureItemTests: XCTestCase {
    func testKindInferenceFromExtension() {
        XCTAssertEqual(CaptureItemKind.infer(from: URL(fileURLWithPath: "/tmp/a.png")), .image)
        XCTAssertEqual(CaptureItemKind.infer(from: URL(fileURLWithPath: "/tmp/a.JPG")), .image)
        XCTAssertEqual(CaptureItemKind.infer(from: URL(fileURLWithPath: "/tmp/a.GIF")), .animatedGIF)
        XCTAssertEqual(CaptureItemKind.infer(from: URL(fileURLWithPath: "/tmp/a.mp4")), .video)
        XCTAssertEqual(CaptureItemKind.infer(from: URL(fileURLWithPath: "/tmp/a.mov")), .video)
        XCTAssertEqual(CaptureItemKind.infer(from: URL(fileURLWithPath: "/tmp/a.xyz")), .image)
    }

    func testWebPKindDependsOnAnimation() {
        let url = URL(fileURLWithPath: "/tmp/a.webp")
        XCTAssertEqual(CaptureItemKind.infer(from: url, webPIsAnimated: false), .image)
        XCTAssertEqual(CaptureItemKind.infer(from: url, webPIsAnimated: true), .animatedWebP)
        XCTAssertEqual(CaptureItemKind.infer(from: URL(fileURLWithPath: "/tmp/a.gif"), webPIsAnimated: true), .animatedGIF)
    }

    func testAnimatedAndVideoFlags() {
        XCTAssertFalse(CaptureItemKind.image.isAnimated)
        XCTAssertTrue(CaptureItemKind.animatedGIF.isAnimated)
        XCTAssertTrue(CaptureItemKind.animatedWebP.isAnimated)
        XCTAssertTrue(CaptureItemKind.video.isAnimated)
        XCTAssertTrue(CaptureItemKind.video.isVideo)
        XCTAssertFalse(CaptureItemKind.animatedGIF.isVideo)
    }

    func testDisplayImageFallsBackToFileOnlyForStillImages() {
        let png = URL(fileURLWithPath: "/tmp/shot.png")
        let thumb = URL(fileURLWithPath: "/tmp/shot.thumb.jpg")
        XCTAssertEqual(CaptureItem(fileURL: png).displayImageURL, png)
        XCTAssertEqual(CaptureItem(fileURL: png, previewURL: thumb).displayImageURL, thumb)

        let clip = URL(fileURLWithPath: "/tmp/clip.mp4")
        XCTAssertNil(CaptureItem(fileURL: clip).displayImageURL)
        XCTAssertEqual(CaptureItem(fileURL: clip, previewURL: thumb).displayImageURL, thumb)
    }

    func testDefaultsDeriveFromFile() {
        let item = CaptureItem(fileURL: URL(fileURLWithPath: "/tmp/dir/tela.gif"))
        XCTAssertEqual(item.kind, .animatedGIF)
        XCTAssertEqual(item.title, "tela.gif")
    }

    func testExplicitKindWins() {
        let item = CaptureItem(kind: .animatedWebP, fileURL: URL(fileURLWithPath: "/tmp/a.webp"), duration: 2.5)
        XCTAssertEqual(item.kind, .animatedWebP)
        XCTAssertEqual(item.duration, 2.5)
    }
}

final class QuickAccessStackTests: XCTestCase {
    private func item(_ name: String) -> CaptureItem {
        CaptureItem(fileURL: URL(fileURLWithPath: "/tmp/\(name)"))
    }

    func testAddKeepsOrderAndNewest() {
        var stack = QuickAccessStack()
        XCTAssertTrue(stack.isEmpty)
        stack.add(item("a.png"))
        stack.add(item("b.png"))
        XCTAssertEqual(stack.count, 2)
        XCTAssertEqual(stack.newest?.title, "b.png")
        XCTAssertEqual(stack.fileURLs.map(\.lastPathComponent), ["a.png", "b.png"])
    }

    func testAddingSameFileMovesItToFrontWithoutDuplicating() {
        var stack = QuickAccessStack()
        stack.add(item("a.png"))
        stack.add(item("b.png"))
        stack.add(item("a.png"))
        XCTAssertEqual(stack.fileURLs.map(\.lastPathComponent), ["b.png", "a.png"])
    }

    func testCapacityDropsOldest() {
        var stack = QuickAccessStack(capacity: 3)
        for name in ["1", "2", "3", "4", "5"] { stack.add(item("\(name).png")) }
        XCTAssertEqual(stack.fileURLs.map(\.lastPathComponent), ["3.png", "4.png", "5.png"])
    }

    func testRemoveById() {
        var stack = QuickAccessStack()
        let a = item("a.png")
        stack.add(a)
        stack.add(item("b.png"))
        XCTAssertTrue(stack.remove(id: a.id))
        XCTAssertFalse(stack.remove(id: a.id))
        XCTAssertEqual(stack.count, 1)
        stack.removeAll()
        XCTAssertTrue(stack.isEmpty)
    }

    func testPruneMissingDropsDeletedFiles() {
        var stack = QuickAccessStack()
        stack.add(item("keep.png"))
        stack.add(item("gone.png"))
        let removed = stack.pruneMissing { $0.lastPathComponent == "keep.png" }
        XCTAssertEqual(removed, 1)
        XCTAssertEqual(stack.fileURLs.map(\.lastPathComponent), ["keep.png"])
    }

    func testPruneMissingUsesRealFileSystemByDefault() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("qa-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let real = dir.appendingPathComponent("real.png")
        try Data([0]).write(to: real)
        var stack = QuickAccessStack()
        stack.add(CaptureItem(fileURL: real))
        stack.add(CaptureItem(fileURL: dir.appendingPathComponent("missing.png")))
        XCTAssertEqual(stack.pruneMissing(), 1)
        XCTAssertEqual(stack.fileURLs, [real])
    }
}

final class QuickAccessSettingsTests: XCTestCase {
    private func freshDefaults() -> UserDefaults {
        let suite = "quickaccess-tests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        addTeardownBlock { defaults.removePersistentDomain(forName: suite) }
        return defaults
    }

    func testDefaultsWhenNothingStored() {
        let settings = QuickAccessSettingsStore(defaults: freshDefaults()).load()
        XCTAssertEqual(settings, QuickAccessSettings.defaults)
        XCTAssertTrue(settings.isEnabled)
        XCTAssertEqual(settings.corner, .bottomRight)
        XCTAssertEqual(settings.timeout, 6)
    }

    func testRoundTrip() {
        let store = QuickAccessSettingsStore(defaults: freshDefaults())
        let custom = QuickAccessSettings(isEnabled: false, corner: .topLeft, timeout: 12)
        store.save(custom)
        XCTAssertEqual(store.load(), custom)
    }

    func testInvalidStoredCornerFallsBackToDefault() {
        let defaults = freshDefaults()
        defaults.set("middle", forKey: QuickAccessSettingsStore.Keys.corner)
        XCTAssertEqual(QuickAccessSettingsStore(defaults: defaults).load().corner, .bottomRight)
    }

    func testTimeoutNormalization() {
        XCTAssertEqual(QuickAccessSettings.normalizedTimeout(0), 0)
        XCTAssertEqual(QuickAccessSettings.normalizedTimeout(-5), 0)
        XCTAssertEqual(QuickAccessSettings.normalizedTimeout(0.5), 2)
        XCTAssertEqual(QuickAccessSettings.normalizedTimeout(10), 10)
        XCTAssertEqual(QuickAccessSettings.normalizedTimeout(999), 30)
        XCTAssertEqual(QuickAccessSettings.normalizedTimeout(.nan), QuickAccessSettings.defaultTimeout)
    }

    func testTimeoutIsNormalizedOnAssignment() {
        var settings = QuickAccessSettings.defaults
        settings.timeout = 500
        XCTAssertEqual(settings.timeout, 30)
        settings.timeout = 0
        XCTAssertFalse(settings.autoDismisses)
    }

    func testPanelOriginForEachCorner() {
        let frame = CGRect(x: 0, y: 25, width: 1440, height: 850)
        let size = CGSize(width: 260, height: 200)
        XCTAssertEqual(QuickAccessCorner.bottomLeft.panelOrigin(in: frame, size: size, margin: 10), CGPoint(x: 10, y: 35))
        XCTAssertEqual(QuickAccessCorner.bottomRight.panelOrigin(in: frame, size: size, margin: 10), CGPoint(x: 1170, y: 35))
        XCTAssertEqual(QuickAccessCorner.topLeft.panelOrigin(in: frame, size: size, margin: 10), CGPoint(x: 10, y: 665))
        XCTAssertEqual(QuickAccessCorner.topRight.panelOrigin(in: frame, size: size, margin: 10), CGPoint(x: 1170, y: 665))
    }

    func testPanelOriginRespectsSecondaryDisplayOffset() {
        let frame = CGRect(x: 1440, y: -200, width: 1920, height: 1080)
        let origin = QuickAccessCorner.bottomRight.panelOrigin(in: frame, size: CGSize(width: 100, height: 100), margin: 0)
        XCTAssertEqual(origin, CGPoint(x: 3260, y: -200))
    }
}

final class QuickAccessDismissalTests: XCTestCase {
    func testExpiresAfterTimeout() {
        var timer = QuickAccessDismissTimer(timeout: 5)
        XCTAssertFalse(timer.advance(by: 4.9))
        XCTAssertTrue(timer.advance(by: 0.2))
        XCTAssertTrue(timer.hasExpired)
        XCTAssertEqual(timer.remaining, 0)
    }

    func testPausedTimerDoesNotAdvanceAndResumesWhereItStopped() {
        var timer = QuickAccessDismissTimer(timeout: 5)
        timer.advance(by: 3)
        timer.setPaused(true)
        XCTAssertFalse(timer.advance(by: 100))
        XCTAssertEqual(timer.remaining, 2, accuracy: 0.0001)
        timer.setPaused(false)
        XCTAssertFalse(timer.advance(by: 1.5))
        XCTAssertTrue(timer.advance(by: 0.6))
    }

    func testRestartRefillsAndCanChangeTimeout() {
        var timer = QuickAccessDismissTimer(timeout: 5)
        timer.advance(by: 4)
        timer.restart()
        XCTAssertEqual(timer.remaining, 5)
        timer.restart(timeout: 10)
        XCTAssertEqual(timer.remaining, 10)
        XCTAssertEqual(timer.timeout, 10)
    }

    func testNeverTimeoutNeverExpires() {
        var timer = QuickAccessDismissTimer(timeout: 0)
        XCTAssertFalse(timer.isActive)
        XCTAssertFalse(timer.advance(by: 10_000))
        XCTAssertFalse(timer.hasExpired)
        XCTAssertEqual(timer.fractionRemaining, 1)
    }

    func testFractionRemaining() {
        var timer = QuickAccessDismissTimer(timeout: 10)
        timer.advance(by: 2.5)
        XCTAssertEqual(timer.fractionRemaining, 0.75, accuracy: 0.0001)
    }

    func testNegativeElapsedIsIgnored() {
        var timer = QuickAccessDismissTimer(timeout: 5)
        timer.advance(by: -3)
        XCTAssertEqual(timer.remaining, 5)
    }

    func testSwipeDismissTowardsNearestEdgeOnly() {
        XCTAssertTrue(QuickAccessSwipePolicy.shouldDismiss(translation: 90, corner: .bottomRight))
        XCTAssertFalse(QuickAccessSwipePolicy.shouldDismiss(translation: 40, corner: .bottomRight))
        XCTAssertFalse(QuickAccessSwipePolicy.shouldDismiss(translation: -200, corner: .topRight))
        XCTAssertTrue(QuickAccessSwipePolicy.shouldDismiss(translation: -90, corner: .bottomLeft))
        XCTAssertFalse(QuickAccessSwipePolicy.shouldDismiss(translation: 200, corner: .topLeft))
    }

    func testSwipeVisualOffsetIsDampedAgainstTheEdge() {
        XCTAssertEqual(QuickAccessSwipePolicy.visualOffset(forTranslation: 50, corner: .bottomRight), 50)
        XCTAssertEqual(QuickAccessSwipePolicy.visualOffset(forTranslation: -50, corner: .bottomRight), -50 * QuickAccessSwipePolicy.resistance)
        XCTAssertEqual(QuickAccessSwipePolicy.visualOffset(forTranslation: -50, corner: .bottomLeft), -50)
        XCTAssertEqual(QuickAccessSwipePolicy.visualOffset(forTranslation: 50, corner: .bottomLeft), 50 * QuickAccessSwipePolicy.resistance)
    }
}
