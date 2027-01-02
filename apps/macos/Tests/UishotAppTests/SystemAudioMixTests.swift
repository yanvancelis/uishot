import AVFoundation
import CoreGraphics
import Foundation
import XCTest

@testable import UishotApp

final class AudioMixConfigTests: TempDirTestCase {
    func testVolumeClampingAndActiveTrackDetection() {
        let over = AudioMixConfig(includeMic: true, includeSystemAudio: true, micVolume: 1.8, systemVolume: -0.4)
        XCTAssertEqual(over.clampedMicVolume, 1.0, accuracy: 0.0001)
        XCTAssertEqual(over.clampedSystemVolume, 0.0, accuracy: 0.0001)

        XCTAssertTrue(over.hasActiveTrack(hasMicAudio: true, hasSystemAudio: false))
        XCTAssertFalse(over.hasActiveTrack(hasMicAudio: false, hasSystemAudio: true), "volume 0 desativa a trilha")

        let muted = AudioMixConfig(includeMic: false, includeSystemAudio: false, micVolume: 1.0, systemVolume: 1.0)
        XCTAssertFalse(muted.hasActiveTrack(hasMicAudio: true, hasSystemAudio: true))
    }

    func testActiveSourcesChecksExistenceFlagsAndVolume() throws {
        let micURL = tempDir.appendingPathComponent("mic.m4a")
        let sysURL = tempDir.appendingPathComponent("sys.m4a")
        let missingURL = tempDir.appendingPathComponent("missing.m4a")
        try Data("mic".utf8).write(to: micURL)
        try Data("sys".utf8).write(to: sysURL)

        let both = AudioMixConfig(includeMic: true, includeSystemAudio: true, micVolume: 0.9, systemVolume: 0.6)
        let activeBoth = both.activeSources(micURL: micURL, systemURL: sysURL)
        XCTAssertEqual(activeBoth.count, 2)
        XCTAssertEqual(activeBoth[0].url, micURL)
        XCTAssertEqual(activeBoth[0].volume, 0.9, accuracy: 0.0001)
        XCTAssertEqual(activeBoth[1].url, sysURL)
        XCTAssertEqual(activeBoth[1].volume, 0.6, accuracy: 0.0001)

        let onlySys = AudioMixConfig(includeMic: false, includeSystemAudio: true, micVolume: 1.0, systemVolume: 0.5)
        let activeSys = onlySys.activeSources(micURL: micURL, systemURL: sysURL)
        XCTAssertEqual(activeSys.count, 1)
        XCTAssertEqual(activeSys[0].url, sysURL)

        let missing = both.activeSources(micURL: missingURL, systemURL: nil)
        XCTAssertTrue(missing.isEmpty)
    }

    func testCodableRoundTrip() throws {
        let cfg = AudioMixConfig(includeMic: true, includeSystemAudio: false, micVolume: 0.72, systemVolume: 0.35)
        let data = try JSONEncoder().encode(cfg)
        let decoded = try JSONDecoder().decode(AudioMixConfig.self, from: data)
        XCTAssertEqual(decoded, cfg)
    }
}

final class SystemAudioPersistenceAndExportTests: TempDirTestCase {
    private func writeSineWAV(url: URL, frequency: Double, duration: Double = 0.6, sampleRate: Double = 48_000) throws {
        let frameCount = AVAudioFrameCount(duration * sampleRate)
        guard let format = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 1),
              let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frameCount),
              let channel = buffer.floatChannelData?[0] else {
            throw NSError(domain: "SystemAudioMixTests", code: 1)
        }
        buffer.frameLength = frameCount
        for i in 0..<Int(frameCount) {
            channel[i] = Float(sin(2.0 * .pi * frequency * Double(i) / sampleRate) * 0.25)
        }
        let file = try AVAudioFile(forWriting: url, settings: format.settings)
        try file.write(from: buffer)
    }

    func testStorePersistsRenamesAndLoadsDualAudioAndAutoZoom() throws {
        let library = tempDir.appendingPathComponent("library", isDirectory: true)
        let micURL = tempDir.appendingPathComponent("mic.m4a")
        let sysURL = tempDir.appendingPathComponent("sys.m4a")
        try Data("mic-data".utf8).write(to: micURL)
        try Data("sys-data".utf8).write(to: sysURL)

        var session = TestFixtures.makeSession(name: "Reuniao", audioURL: micURL)
        session.systemAudioURL = sysURL
        let autoZooms = [
            AutoZoomSegment(start: 0.1, end: 0.8, zoomScale: 1.8, focusX: 0.4, focusY: 0.6, isAccepted: true, clickCount: 2)
        ]
        let zoomConfig = AutoZoomConfig(zoomScale: 1.8, mergeWindow: 1.2)
        let mixConfig = AudioMixConfig(includeMic: true, includeSystemAudio: true, micVolume: 0.9, systemVolume: 0.4)

        let saved = try FlowProjectStore.saveNewTake(
            session: session,
            pointerConfig: PointerConfig(),
            webcamConfig: WebcamConfig(),
            exportPreset: .retina,
            autoZoomSegments: autoZooms,
            autoZoomConfig: zoomConfig,
            audioMixConfig: mixConfig,
            in: library
        )
        XCTAssertTrue(saved.summary.hasAudio)
        XCTAssertTrue(saved.summary.hasSystemAudio)
        XCTAssertEqual(saved.persistedSystemAudioURL?.lastPathComponent, "Reuniao-sistema.m4a")

        let renamed = try FlowProjectStore.renameTake(folderURL: saved.folderURL, newName: "Demo Final")
        XCTAssertEqual(renamed.newAudioURL?.lastPathComponent, "Demo Final.m4a")
        XCTAssertEqual(renamed.newSystemAudioURL?.lastPathComponent, "Demo Final-sistema.m4a")

        let loaded = try FlowProjectStore.loadTake(from: renamed.newFolderURL)
        XCTAssertEqual(loaded.session.audioURL?.lastPathComponent, "Demo Final.m4a")
        XCTAssertEqual(loaded.session.systemAudioURL?.lastPathComponent, "Demo Final-sistema.m4a")
        XCTAssertEqual(loaded.audioMixConfig, mixConfig)
        XCTAssertEqual(loaded.autoZoomSegments, autoZooms)
        XCTAssertEqual(loaded.autoZoomConfig, zoomConfig)
    }

    func testExportMP4MixesMicAndSystemAudioTracks() async throws {
        let micURL = tempDir.appendingPathComponent("mic.wav")
        let sysURL = tempDir.appendingPathComponent("sys.wav")
        try writeSineWAV(url: micURL, frequency: 440, duration: 0.8)
        try writeSineWAV(url: sysURL, frequency: 880, duration: 0.8)

        var session = TestFixtures.makeSession(name: "Mix", duration: 0.8, audioURL: micURL, withCamera: false)
        session.systemAudioURL = sysURL

        let outURL = tempDir.appendingPathComponent("mixed.mp4")
        let mix = AudioMixConfig(includeMic: true, includeSystemAudio: true, micVolume: 0.8, systemVolume: 0.5)

        let exported = try await FlowVideoExporter.exportMP4(
            session: session,
            pointerConfig: PointerConfig(),
            subtitles: [],
            includeSubtitles: false,
            includeAudio: true,
            audioMixConfig: mix,
            maxWidth: 320,
            fps: 10,
            destinationURL: outURL,
            onProgress: { _ in }
        )

        XCTAssertTrue(FileManager.default.fileExists(atPath: exported.path))
        let asset = AVURLAsset(url: exported)
        let videoTracks = try await asset.loadTracks(withMediaType: .video)
        let audioTracks = try await asset.loadTracks(withMediaType: .audio)
        XCTAssertFalse(videoTracks.isEmpty, "MP4 exportado deve conter trilha de vídeo")
        XCTAssertFalse(audioTracks.isEmpty, "MP4 exportado deve conter trilha de áudio mixada")

        // Caso apenas áudio do sistema
        let sysOnlyOut = tempDir.appendingPathComponent("sys-only.mp4")
        let sysOnlyMix = AudioMixConfig(includeMic: false, includeSystemAudio: true, micVolume: 1.0, systemVolume: 0.7)
        let exportedSys = try await FlowVideoExporter.exportMP4(
            session: session,
            pointerConfig: PointerConfig(),
            subtitles: [],
            includeSubtitles: false,
            includeAudio: true,
            audioMixConfig: sysOnlyMix,
            maxWidth: 320,
            fps: 10,
            destinationURL: sysOnlyOut,
            onProgress: { _ in }
        )
        let sysAsset = AVURLAsset(url: exportedSys)
        let sysAudioTracks = try await sysAsset.loadTracks(withMediaType: .audio)
        XCTAssertFalse(sysAudioTracks.isEmpty, "MP4 com apenas áudio do sistema deve conter trilha de áudio")

        // Caso ambas mutadas
        let mutedOut = tempDir.appendingPathComponent("muted.mp4")
        let mutedMix = AudioMixConfig(includeMic: false, includeSystemAudio: false, micVolume: 1.0, systemVolume: 1.0)
        let exportedMuted = try await FlowVideoExporter.exportMP4(
            session: session,
            pointerConfig: PointerConfig(),
            subtitles: [],
            includeSubtitles: false,
            includeAudio: false,
            audioMixConfig: mutedMix,
            maxWidth: 320,
            fps: 10,
            destinationURL: mutedOut,
            onProgress: { _ in }
        )
        let mutedAsset = AVURLAsset(url: exportedMuted)
        let mutedAudioTracks = try await mutedAsset.loadTracks(withMediaType: .audio)
        XCTAssertTrue(mutedAudioTracks.isEmpty, "MP4 com ambas faixas mutadas não deve ter trilha de áudio")
    }
}
