import AppKit
import CoreGraphics
import SwiftUI
import UishotFFI

struct LivePreviewView: View {
    @Bindable var vm: StudioViewModel

    private let windowTopInset: CGFloat = 0
    private let windowHorizontalInset: CGFloat = 0

    var body: some View {
        GeometryReader { geo in
            let available = CGSize(
                width: max(280, geo.size.width - windowHorizontalInset * 2),
                height: max(240, geo.size.height - windowTopInset)
            )

            ZStack {
                Color(nsColor: .underPageBackgroundColor)

                if vm.captureChannel == .desktop {
                    DesktopPreviewStageView(vm: vm)
                } else if let image = vm.previewImage {
                    let isWindowMode = vm.previewPresetId == "window"
                    GeometryReader { canvasGeo in
                        let displayedRect: CGRect = {
                            if isWindowMode {
                                return CGRect(origin: .zero, size: canvasGeo.size)
                            }
                            let css = vm.previewCssSize
                            guard css.width > 0, css.height > 0, canvasGeo.size.width > 0, canvasGeo.size.height > 0 else {
                                return CGRect(origin: .zero, size: canvasGeo.size)
                            }
                            let fit = min(canvasGeo.size.width / css.width, canvasGeo.size.height / css.height)
                            let w = css.width * fit
                            let h = css.height * fit
                            return CGRect(
                                x: (canvasGeo.size.width - w) / 2,
                                y: (canvasGeo.size.height - h) / 2,
                                width: w,
                                height: h
                            )
                        }()

                        ZStack {
                            LiveCanvasView(
                                image: image,
                                cssSize: vm.previewCssSize,
                                fillBounds: isWindowMode,
                                pointerConfig: vm.pointerConfig,
                                webcamConfig: vm.webcamConfig,
                                webcamImage: (vm.isRecordingFlow && vm.isWebcamActive) ? vm.liveWebcamImage : nil,
                                isRecordingFlow: vm.isRecordingFlow,
                                onMouse: { type, x, y, btn, count in
                                    vm.engine.liveMouse(eventType: type, x: x, y: y, button: btn, clickCount: count)
                                },
                                onWheel: { x, y, dx, dy in
                                    vm.engine.liveWheel(x: x, y: y, dx: dx, dy: dy)
                                },
                                onKey: { type, text, key in
                                    vm.engine.liveKey(eventType: type, text: text, key: key)
                                },
                                onCursorSample: { pt, visible, pressed in
                                    vm.recordCursorSample(cssPoint: pt, isVisible: visible, isPressed: pressed)
                                },
                                onRecordedClick: { pt in
                                    vm.recordFlowClick(cssPoint: pt)
                                }
                            )

                            if vm.isRegionSelectionMode && !vm.isRecordingFlow {
                                RegionSelectionOverlayView(
                                    contentRect: displayedRect,
                                    logicalSize: vm.previewCssSize,
                                    scaleFactor: CGFloat(max(1, Int(vm.scale))),
                                    selection: $vm.regionSelectionRect,
                                    isCapturing: vm.isBusy || vm.isCountdownActive,
                                    onCapture: { vm.captureSelectedRegion(copyToClipboard: false) },
                                    onCopy: { vm.captureSelectedRegion(copyToClipboard: true) },
                                    onCancel: { vm.clearRegionSelection() }
                                )
                            }
                        }
                    }
                    .padding(.top, isWindowMode ? windowTopInset : 18)
                    .padding(.horizontal, isWindowMode ? windowHorizontalInset : 22)
                    .padding(.bottom, isWindowMode ? 0 : 18)
                    .overlay(alignment: .top) {
                        if vm.isRecordingFlow {
                            FlowRecordingHUD(vm: vm)
                                .padding(.top, 14)
                                .transition(.move(edge: .top).combined(with: .opacity))
                        }
                    }
                    .animation(.spring(response: 0.25, dampingFraction: 0.85), value: vm.isRecordingFlow)
                } else if vm.isOpeningLive {
                    VStack(spacing: 12) {
                        ProgressView()
                            .controlSize(.regular)
                        Text("Abrindo preview ao vivo…")
                            .font(.system(size: 13))
                            .foregroundStyle(.secondary)
                    }
                } else if vm.isWaitingForManagedBrowser {
                    VStack(spacing: 12) {
                        if vm.browserDownloadFraction > 0 {
                            ProgressView(value: vm.browserDownloadFraction)
                                .frame(width: 280)
                        } else {
                            ProgressView()
                                .controlSize(.regular)
                        }

                        Text("Preparando motor próprio de captura…")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(.primary)

                        Text(vm.browserDownloadDetail.isEmpty
                             ? vm.browserDownloadPhase
                             : "\(vm.browserDownloadPhase) \(vm.browserDownloadDetail)")
                            .font(.system(size: 12).monospacedDigit())
                            .foregroundStyle(.secondary)

                        Text("Download único, sem precisar acessar outros apps do seu Mac.")
                            .font(.system(size: 11.5))
                            .foregroundStyle(.secondary.opacity(0.8))
                            .padding(.top, 2)
                    }
                    .multilineTextAlignment(.center)
                    .padding(32)
                } else if vm.availableBrowsers.isEmpty {
                    VStack(spacing: 12) {
                        Image(systemName: "globe.badge.chevron.backward")
                            .font(.system(size: 36, weight: .light))
                            .foregroundStyle(.secondary.opacity(0.8))

                        Text("Nenhum navegador Chromium encontrado")
                            .font(.system(size: 17, weight: .semibold))
                            .foregroundStyle(.primary)

                        Text("Instale Chrome, Edge ou Brave, ou baixe o Chromium integrado para começar.")
                            .font(.system(size: 13))
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                            .frame(maxWidth: 380)

                        if vm.isDownloadingBrowser {
                            VStack(spacing: 6) {
                                if vm.browserDownloadFraction > 0 {
                                    ProgressView(value: vm.browserDownloadFraction)
                                        .frame(width: 260)
                                } else {
                                    ProgressView()
                                        .controlSize(.regular)
                                }
                                Text(vm.browserDownloadDetail.isEmpty
                                     ? vm.browserDownloadPhase
                                     : "\(vm.browserDownloadPhase) \(vm.browserDownloadDetail)")
                                    .font(.system(size: 11.5).monospacedDigit())
                                    .foregroundStyle(.secondary)
                            }
                            .padding(.top, 4)
                        } else {
                            Button("Baixar Chromium integrado") {
                                vm.installManagedBrowser()
                            }
                            .buttonStyle(.borderedProminent)
                            .controlSize(.regular)
                            .padding(.top, 4)
                        }
                    }
                    .multilineTextAlignment(.center)
                    .padding(32)
                } else {
                    VStack(spacing: 0) {
                        DevicesIllustration()
                            .foregroundStyle(.secondary.opacity(0.75))
                            .padding(.bottom, 16)

                        Text("Capture qualquer página em alta qualidade")
                            .font(.system(size: 17, weight: .semibold))
                            .foregroundStyle(.primary)
                            .padding(.bottom, 6)

                        HStack(spacing: 4) {
                            Text("Digite um endereço acima e pressione")
                                .foregroundStyle(.secondary)
                            Text("↩")
                                .font(.system(size: 11, weight: .medium))
                                .foregroundStyle(.secondary)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(
                                    RoundedRectangle(cornerRadius: 4, style: .continuous)
                                        .fill(Color.primary.opacity(0.08))
                                )
                        }
                        .font(.system(size: 13))

                        if vm.isDownloadingBrowser {
                            HStack(spacing: 8) {
                                if vm.browserDownloadFraction > 0 {
                                    ProgressView(value: vm.browserDownloadFraction)
                                        .frame(width: 96)
                                } else {
                                    ProgressView()
                                        .controlSize(.mini)
                                }
                                Text(vm.browserDownloadFraction > 0
                                     ? String(format: "Preparando motor integrado… %.0f%%", vm.browserDownloadFraction * 100)
                                     : "Preparando motor integrado…")
                                    .font(.system(size: 11.5).monospacedDigit())
                                    .foregroundStyle(.secondary)
                            }
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .background(
                                Capsule(style: .continuous)
                                    .fill(Color.primary.opacity(0.06))
                            )
                            .padding(.top, 18)
                        }

                        if !vm.localhostServices.isEmpty {
                            LocalhostServicesSection(
                                services: vm.localhostServices,
                                isScanning: vm.isScanningLocalhost,
                                onRefresh: { vm.refreshLocalhostServices() },
                                onSelect: { service in vm.openLocalhostService(service) }
                            )
                            .padding(.top, 26)
                        }
                    }
                    .multilineTextAlignment(.center)
                    .padding(32)
                }
            }
            .frame(width: geo.size.width, height: geo.size.height)
            .overlay(alignment: .top) {
                if let remaining = vm.captureCountdownRemaining, !vm.isDesktopFloatingHUDVisible {
                    CaptureCountdownOverlayView(
                        remaining: remaining,
                        total: vm.captureCountdownTotal,
                        isRecording: vm.captureCountdownIsRecording,
                        onCancel: { vm.cancelCaptureCountdown() }
                    )
                    .padding(.top, 18)
                    .transition(.move(edge: .top).combined(with: .opacity))
                }
            }
            .animation(.spring(response: 0.25, dampingFraction: 0.86), value: vm.captureCountdownRemaining)
            .onAppear {
                vm.updateWindowCanvasSize(available)
            }
            .onChange(of: geo.size) { _, newSize in
                vm.updateWindowCanvasSize(
                    CGSize(
                        width: max(280, newSize.width - windowHorizontalInset * 2),
                        height: max(240, newSize.height - windowTopInset)
                    )
                )
            }
        }
    }
}

private struct CaptureCountdownOverlayView: View {
    let remaining: Int
    let total: Int
    let isRecording: Bool
    let onCancel: () -> Void

    @State private var keyMonitor: Any?

    private var progress: CGFloat {
        guard total > 0 else { return 0 }
        return min(1, max(0, CGFloat(remaining) / CGFloat(total)))
    }

    var body: some View {
        HStack(spacing: 12) {
            ZStack {
                Circle()
                    .stroke(Color.primary.opacity(0.14), lineWidth: 2.5)
                    .frame(width: 28, height: 28)

                Circle()
                    .trim(from: 0, to: progress)
                    .stroke(
                        Color.uishotBrand,
                        style: StrokeStyle(lineWidth: 2.5, lineCap: .round)
                    )
                    .frame(width: 28, height: 28)
                    .rotationEffect(.degrees(-90))
                    .animation(.easeOut(duration: 0.25), value: remaining)

                Text("\(remaining)")
                    .font(.system(size: 13, weight: .bold).monospacedDigit())
                    .foregroundStyle(.primary)
            }

            VStack(alignment: .leading, spacing: 1) {
                Text(isRecording ? "Gravando em \(remaining)s" : "Capturando em \(remaining)s")
                    .font(.system(size: 12.5, weight: .semibold).monospacedDigit())
                    .foregroundStyle(.primary)
                Text("Pressione Esc para cancelar")
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
            }

            Button(action: onCancel) {
                Text("Cancelar")
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 12)
                    .frame(height: 26)
                    .background(Capsule(style: .continuous).fill(Color.red))
            }
            .buttonStyle(.plain)
            .help("Cancelar contagem regressiva (Esc)")
        }
        .padding(.leading, 10)
        .padding(.trailing, 8)
        .padding(.vertical, 8)
        .background(.ultraThinMaterial, in: Capsule(style: .continuous))
        .overlay(
            Capsule(style: .continuous)
                .strokeBorder(Color.primary.opacity(0.14), lineWidth: 0.85)
        )
        .shadow(color: .black.opacity(0.22), radius: 16, y: 6)
        .onAppear {
            keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
                if event.keyCode == 53 {
                    onCancel()
                    return nil
                }
                return event
            }
        }
        .onDisappear {
            if let monitor = keyMonitor {
                NSEvent.removeMonitor(monitor)
                keyMonitor = nil
            }
        }
    }
}

private struct DesktopPreviewStageView: View {
    @Bindable var vm: StudioViewModel

    var body: some View {
        ZStack {
            if let image = vm.desktopPreviewImage {
                GeometryReader { geo in
                    let maxW = max(200, geo.size.width - 44)
                    let maxH = max(160, geo.size.height - 36)
                    let imgW = CGFloat(max(1, image.width))
                    let imgH = CGFloat(max(1, image.height))
                    let fit = min(maxW / imgW, maxH / imgH)
                    let drawW = imgW * fit
                    let drawH = imgH * fit
                    let displayedRect = CGRect(
                        x: (geo.size.width - drawW) / 2,
                        y: (geo.size.height - drawH) / 2,
                        width: drawW,
                        height: drawH
                    )

                    ZStack {
                        Image(decorative: image, scale: 1.0)
                            .resizable()
                            .scaledToFit()
                            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .strokeBorder(Color.primary.opacity(0.14), lineWidth: 1)
                            )
                            .shadow(color: .black.opacity(0.24), radius: 18, y: 6)
                            .frame(width: drawW, height: drawH)
                            .position(x: displayedRect.midX, y: displayedRect.midY)

                        if vm.isRegionSelectionMode && !vm.isRecordingFlow {
                            RegionSelectionOverlayView(
                                contentRect: displayedRect,
                                logicalSize: vm.desktopPreviewLogicalSize,
                                scaleFactor: CGFloat(max(1, vm.desktopScale)),
                                selection: $vm.regionSelectionRect,
                                isCapturing: vm.isBusy || vm.isCountdownActive,
                                onCapture: { vm.captureSelectedRegion(copyToClipboard: false) },
                                onCopy: { vm.captureSelectedRegion(copyToClipboard: true) },
                                onCancel: { vm.clearRegionSelection() }
                            )
                        }
                    }
                    .frame(width: geo.size.width, height: geo.size.height)
                }
            } else if let target = vm.desktopTarget {
                VStack(spacing: 16) {
                    if let thumb = target.thumbnail {
                        Image(nsImage: thumb)
                            .resizable()
                            .scaledToFit()
                            .frame(maxWidth: 420, maxHeight: 240)
                            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 14, style: .continuous)
                                    .strokeBorder(Color.primary.opacity(0.14), lineWidth: 1)
                            )
                            .shadow(color: .black.opacity(0.22), radius: 16, y: 6)
                    } else {
                        Image(systemName: target.sfSymbolName)
                            .font(.system(size: 40, weight: .light))
                            .foregroundStyle(.secondary)
                    }

                    VStack(spacing: 4) {
                        Text(target.displayName)
                            .font(.system(size: 16, weight: .semibold))
                        Text(target.subtitle)
                            .font(.system(size: 12.5).monospacedDigit())
                            .foregroundStyle(.secondary)
                    }

                    HStack(spacing: 10) {
                        if target.isDisplay {
                            Button {
                                vm.enterDesktopFloatingHUD(hideMainWindow: true)
                            } label: {
                                Text("Abrir HUD flutuante")
                                    .font(.system(size: 12.5, weight: .semibold))
                                    .foregroundStyle(.white)
                                    .padding(.horizontal, 16)
                                    .frame(height: 34)
                                    .background(Capsule(style: .continuous).fill(Color.uishotBrand))
                            }
                            .buttonStyle(.plain)
                        } else {
                            Button {
                                vm.startDesktopWindowPreview()
                            } label: {
                                Text("Iniciar preview")
                                    .font(.system(size: 12.5, weight: .semibold))
                                    .foregroundStyle(.white)
                                    .padding(.horizontal, 16)
                                    .frame(height: 34)
                                    .background(Capsule(style: .continuous).fill(Color.uishotBrand))
                            }
                            .buttonStyle(.plain)
                        }

                        Button {
                            vm.openDesktopPicker()
                        } label: {
                            Text("Trocar tela ou janela")
                                .font(.system(size: 12.5, weight: .medium))
                                .padding(.horizontal, 14)
                                .frame(height: 34)
                                .background(Capsule(style: .continuous).fill(Color.primary.opacity(0.08)))
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(32)
            } else {
                VStack(spacing: 12) {
                    Image(systemName: "macwindow.on.rectangle")
                        .font(.system(size: 40, weight: .light))
                        .foregroundStyle(.secondary.opacity(0.75))

                    Text("Capture qualquer janela ou tela em alta qualidade")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(.primary)

                    Text("Escolha um monitor inteiro ou uma janela específica para tirar prints ou gravar fluxos com microfone e webcam.")
                        .font(.system(size: 13))
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: 420)

                    Button {
                        vm.openDesktopPicker()
                    } label: {
                        Text("Escolher janela ou tela")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 18)
                            .frame(height: 36)
                            .background(Capsule(style: .continuous).fill(Color.uishotBrand))
                    }
                    .buttonStyle(.plain)
                    .padding(.top, 6)
                }
                .multilineTextAlignment(.center)
                .padding(32)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

private struct LocalhostServicesSection: View {
    let services: [FfiLocalhostService]
    let isScanning: Bool
    let onRefresh: () -> Void
    let onSelect: (FfiLocalhostService) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Text("Servidores locais em execução")
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(.secondary)

                Spacer()

                if isScanning {
                    ProgressView()
                        .controlSize(.mini)
                        .frame(width: 18, height: 18)
                } else {
                    Button(action: onRefresh) {
                        Image(systemName: "arrow.clockwise")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(.secondary)
                            .frame(width: 20, height: 20)
                            .contentShape(Circle())
                    }
                    .buttonStyle(.plain)
                    .help("Atualizar servidores locais")
                }
            }
            .padding(.horizontal, 4)

            if services.count > 4 {
                ScrollView(.vertical, showsIndicators: true) {
                    rowsList
                }
                .frame(maxHeight: 240)
            } else {
                rowsList
            }
        }
        .frame(maxWidth: 440)
        .multilineTextAlignment(.leading)
    }

    private var rowsList: some View {
        VStack(spacing: 6) {
            ForEach(services, id: \.port) { service in
                LocalhostServerRow(service: service) {
                    onSelect(service)
                }
            }
        }
    }
}

private struct LocalhostServerRow: View {
    let service: FfiLocalhostService
    let action: () -> Void

    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: "terminal")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(isHovered ? Color.uishotAccent : Color.secondary)
                    .frame(width: 28, height: 28)
                    .background(
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .fill(isHovered ? Color.uishotAccent.opacity(0.14) : Color.primary.opacity(0.06))
                    )

                VStack(alignment: .leading, spacing: 2) {
                    Text(service.title)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.primary)
                        .lineLimit(1)

                    Text(service.displayAddress)
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }

                Spacer(minLength: 8)

                Image(systemName: "arrow.up.right")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(isHovered ? Color.uishotAccent : Color.secondary.opacity(0.6))
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(isHovered ? Color.primary.opacity(0.08) : Color.primary.opacity(0.04))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(
                        isHovered ? Color.uishotAccent.opacity(0.45) : Color.primary.opacity(0.08),
                        lineWidth: 1
                    )
            )
            .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            isHovered = hovering
        }
    }
}

private struct DevicesIllustration: View {
    var body: some View {
        ZStack(alignment: .bottomTrailing) {
            RoundedRectangle(cornerRadius: 4, style: .continuous)
                .strokeBorder(lineWidth: 2)
                .frame(width: 40, height: 28)
                .offset(x: -18, y: -12)

            RoundedRectangle(cornerRadius: 3.5, style: .continuous)
                .fill(Color(nsColor: .underPageBackgroundColor))
                .overlay(
                    RoundedRectangle(cornerRadius: 3.5, style: .continuous)
                        .strokeBorder(lineWidth: 2)
                )
                .frame(width: 18, height: 26)
                .offset(x: -6, y: -2)

            RoundedRectangle(cornerRadius: 3, style: .continuous)
                .fill(Color(nsColor: .underPageBackgroundColor))
                .overlay(
                    RoundedRectangle(cornerRadius: 3, style: .continuous)
                        .strokeBorder(lineWidth: 2)
                )
                .frame(width: 12, height: 21)
                .offset(x: 4, y: 2)
        }
        .frame(width: 72, height: 50)
    }
}

private struct FlowRecordingHUD: View {
    @Bindable var vm: StudioViewModel
    @State private var showPointerPopover = false
    @State private var hexDraft = "#FF6543"
    @State private var pulse = false

    var body: some View {
        HStack(spacing: 10) {
            HStack(spacing: 6) {
                Circle()
                    .fill(Color.red)
                    .frame(width: 8, height: 8)
                    .opacity(pulse ? 1.0 : 0.4)
                    .animation(.easeInOut(duration: 0.7).repeatForever(autoreverses: true), value: pulse)

                Text(FlowExporter.formatDuration(vm.recordingElapsed))
                    .font(.system(size: 12, weight: .semibold).monospacedDigit())
                    .foregroundStyle(.primary)

                Text("· \(vm.recordedStepsCount) \(vm.recordedStepsCount == 1 ? "passo" : "passos")")
                    .font(.system(size: 11.5))
                    .foregroundStyle(.primary.opacity(0.76))
            }

            Divider()
                .frame(height: 16)

            Button {
                vm.toggleRecordingMicMute()
            } label: {
                let micOn = vm.isAudioRecordingActive && !vm.isRecordingMicMuted
                HStack(spacing: 4) {
                    Image(systemName: micOn ? "mic.fill" : "mic.slash")
                        .font(.system(size: 11))
                        .foregroundStyle(micOn ? Color.uishotAccent : Color.secondary)

                    if micOn {
                        HStack(spacing: 1.5) {
                            ForEach(0..<3, id: \.self) { bar in
                                let threshold = Float(bar + 1) * 0.22
                                let active = vm.micInputLevel >= threshold
                                RoundedRectangle(cornerRadius: 1, style: .continuous)
                                    .fill(active ? Color.uishotAccent : Color.primary.opacity(0.2))
                                    .frame(width: 2.5, height: CGFloat(5 + bar * 3))
                            }
                        }
                    }
                }
                .padding(.horizontal, 6)
                .padding(.vertical, 3)
                .background(
                    Capsule(style: .continuous)
                        .fill(Color.primary.opacity(0.08))
                )
            }
            .buttonStyle(.plain)
            .disabled(vm.selectedMicId.isEmpty)
            .help(vm.selectedMicId.isEmpty
                  ? "Microfone desativado no menu Captura"
                  : (vm.isRecordingMicMuted ? "Reativar microfone" : "Silenciar microfone"))

            Button {
                vm.toggleRecordingWebcam()
            } label: {
                Image(systemName: vm.isWebcamActive ? "video.fill" : "video.slash.fill")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(vm.isWebcamActive ? Color.uishotAccent : Color.primary.opacity(0.82))
                    .frame(minWidth: 28, minHeight: 20)
                    .padding(.horizontal, 5)
                    .padding(.vertical, 2)
                    .background(
                        Capsule(style: .continuous)
                            .fill(Color.primary.opacity(vm.isWebcamActive ? 0.14 : 0.10))
                    )
            }
            .buttonStyle(.plain)
            .help(vm.isWebcamActive ? "Desativar webcam" : "Ativar webcam")

            Divider()
                .frame(height: 16)

            Button {
                vm.markManualFlowStep()
            } label: {
                Label("Marcar tela", systemImage: "bookmark")
                    .font(.system(size: 11.5, weight: .medium))
            }
            .buttonStyle(.plain)
            .help("Marcar tela atual no fluxo (⌘K)")

            Button {
                hexDraft = vm.pointerConfig.hexColor
                showPointerPopover.toggle()
            } label: {
                HStack(spacing: 5) {
                    Circle()
                        .fill(PointerColorUtils.swiftUIColor(from: vm.pointerConfig.hexColor))
                        .frame(width: 10, height: 10)
                    Image(systemName: vm.pointerConfig.style.iconName)
                        .font(.system(size: 11.5))
                }
                .padding(.horizontal, 6)
                .padding(.vertical, 3)
                .background(
                    Capsule(style: .continuous)
                        .fill(Color.primary.opacity(0.08))
                )
            }
            .buttonStyle(.plain)
            .help("Estilo e cor do ponteiro")
            .popover(isPresented: $showPointerPopover, arrowEdge: .bottom) {
                VStack(alignment: .leading, spacing: 10) {
                    Text("Apontador")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(.secondary)

                    Picker("", selection: $vm.pointerConfig.style) {
                        ForEach(PointerStyle.allCases) { style in
                            Text(style.shortLabel).tag(style)
                        }
                    }
                    .labelsHidden()
                    .pickerStyle(.segmented)

                    if vm.pointerConfig.style == .agent || vm.pointerConfig.style == .circle {
                        HStack(spacing: 6) {
                            ForEach(vm.pagePrimaryColors, id: \.self) { swatch in
                                Button {
                                    vm.pointerConfig.hexColor = swatch
                                    hexDraft = swatch
                                } label: {
                                    Circle()
                                        .fill(PointerColorUtils.swiftUIColor(from: swatch))
                                        .frame(width: 18, height: 18)
                                        .overlay(
                                            Circle()
                                                .strokeBorder(
                                                    vm.pointerConfig.hexColor == swatch ? Color.white : Color.clear,
                                                    lineWidth: 2
                                                )
                                        )
                                }
                                .buttonStyle(.plain)
                                .help(swatch)
                            }
                        }

                        TextField("#FF6543", text: $hexDraft)
                            .textFieldStyle(.roundedBorder)
                            .controlSize(.small)
                            .font(.system(size: 11.5))
                            .onChange(of: hexDraft) { _, val in
                                if let norm = PointerColorUtils.normalizeHex(val) {
                                    vm.pointerConfig.hexColor = norm
                                }
                            }
                    }

                    if vm.pointerConfig.style == .agent {
                        TextField("Etiqueta (ex: uishot)", text: $vm.pointerConfig.badgeText)
                            .textFieldStyle(.roundedBorder)
                            .controlSize(.small)
                    }
                }
                .padding(12)
                .frame(width: 240)
            }

            Button {
                vm.stopFlowRecording()
            } label: {
                Label("Parar", systemImage: "stop.fill")
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(
                        Capsule(style: .continuous)
                            .fill(Color.red)
                    )
            }
            .buttonStyle(.plain)
            .help("Encerrar gravação e revisar fluxo (⌘⇧G)")
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 7)
        .background(.regularMaterial, in: Capsule(style: .continuous))
        .overlay(
            Capsule(style: .continuous)
                .strokeBorder(Color.primary.opacity(0.12), lineWidth: 1)
        )
        .shadow(color: .black.opacity(0.18), radius: 12, y: 4)
        .onAppear { pulse = true }
    }
}

private struct LiveCanvasView: NSViewRepresentable {
    let image: CGImage
    let cssSize: CGSize
    let fillBounds: Bool
    let pointerConfig: PointerConfig
    let webcamConfig: WebcamConfig
    let webcamImage: CGImage?
    let isRecordingFlow: Bool
    let onMouse: (String, Double, Double, String, UInt32) -> Void
    let onWheel: (Double, Double, Double, Double) -> Void
    let onKey: (String, String, String) -> Void
    let onCursorSample: (CGPoint, Bool, Bool) -> Void
    let onRecordedClick: (CGPoint) -> Void

    func makeNSView(context: Context) -> LiveCanvasNSView {
        let view = LiveCanvasNSView()
        view.onMouse = onMouse
        view.onWheel = onWheel
        view.onKey = onKey
        view.onCursorSample = onCursorSample
        view.onRecordedClick = onRecordedClick
        view.fillBounds = fillBounds
        view.pointerConfig = pointerConfig
        view.webcamConfig = webcamConfig
        view.webcamImage = webcamImage
        view.isRecordingFlow = isRecordingFlow
        return view
    }

    func updateNSView(_ nsView: LiveCanvasNSView, context: Context) {
        nsView.onMouse = onMouse
        nsView.onWheel = onWheel
        nsView.onKey = onKey
        nsView.onCursorSample = onCursorSample
        nsView.onRecordedClick = onRecordedClick
        nsView.cssSize = cssSize
        nsView.fillBounds = fillBounds
        nsView.pointerConfig = pointerConfig
        nsView.webcamConfig = webcamConfig
        nsView.webcamImage = webcamImage
        nsView.isRecordingFlow = isRecordingFlow
        nsView.currentImage = image
    }
}

private final class LiveCanvasNSView: NSView {
    private static let invisibleCursor: NSCursor = {
        let img = NSImage(size: NSSize(width: 1, height: 1))
        img.lockFocus()
        NSColor.clear.set()
        NSRect(x: 0, y: 0, width: 1, height: 1).fill()
        img.unlockFocus()
        return NSCursor(image: img, hotSpot: .zero)
    }()

    var currentImage: CGImage? {
        didSet { needsDisplay = true }
    }
    var cssSize: CGSize = CGSize(width: 920, height: 680)
    var fillBounds: Bool = true {
        didSet { needsDisplay = true }
    }
    var webcamConfig = WebcamConfig() {
        didSet {
            if oldValue != webcamConfig { needsDisplay = true }
        }
    }
    var webcamImage: CGImage? {
        didSet { needsDisplay = true }
    }
    var pointerConfig = PointerConfig() {
        didSet {
            if oldValue != pointerConfig {
                window?.invalidateCursorRects(for: self)
                needsDisplay = true
            }
        }
    }
    var isRecordingFlow: Bool = false {
        didSet {
            if oldValue != isRecordingFlow {
                window?.invalidateCursorRects(for: self)
                if !isRecordingFlow {
                    activeRipples.removeAll()
                    rippleTimer?.invalidate()
                    rippleTimer = nil
                }
                needsDisplay = true
            }
        }
    }
    var onMouse: ((String, Double, Double, String, UInt32) -> Void)?
    var onWheel: ((Double, Double, Double, Double) -> Void)?
    var onKey: ((String, String, String) -> Void)?
    var onCursorSample: ((CGPoint, Bool, Bool) -> Void)?
    var onRecordedClick: ((CGPoint) -> Void)?

    private var hoverTrackingArea: NSTrackingArea?
    private var hoverCssPoint: CGPoint?
    private var isMousePressed: Bool = false
    private var lastMoveSentAt: TimeInterval = 0
    private var activeRipples: [(point: CGPoint, startedAt: TimeInterval)] = []
    private var rippleTimer: Timer?

    override var acceptsFirstResponder: Bool { true }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let hoverTrackingArea {
            removeTrackingArea(hoverTrackingArea)
        }
        let area = NSTrackingArea(
            rect: bounds,
            options: [.mouseMoved, .mouseEnteredAndExited, .cursorUpdate, .activeInKeyWindow, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        hoverTrackingArea = area
    }

    override func resetCursorRects() {
        super.resetCursorRects()
        if isRecordingFlow && pointerConfig.style != .hidden {
            addCursorRect(bounds, cursor: Self.invisibleCursor)
        }
    }

    override func cursorUpdate(with event: NSEvent) {
        if isRecordingFlow && pointerConfig.style != .hidden {
            Self.invisibleCursor.set()
        } else {
            NSCursor.arrow.set()
        }
    }

    private func imageRect() -> CGRect {
        if fillBounds {
            return bounds
        }
        guard cssSize.width > 0, cssSize.height > 0, bounds.width > 0, bounds.height > 0 else {
            return bounds
        }
        let scale = min(bounds.width / cssSize.width, bounds.height / cssSize.height)
        let w = cssSize.width * scale
        let h = cssSize.height * scale
        return CGRect(
            x: (bounds.width - w) / 2,
            y: (bounds.height - h) / 2,
            width: w,
            height: h
        )
    }

    private func toCssPoint(_ event: NSEvent) -> (Double, Double)? {
        let local = convert(event.locationInWindow, from: nil)
        let rect = imageRect()
        guard rect.contains(local), rect.width > 0, rect.height > 0 else { return nil }
        let nx = (local.x - rect.minX) / rect.width
        let ny = 1.0 - ((local.y - rect.minY) / rect.height)
        return (Double(nx * cssSize.width), Double(ny * cssSize.height))
    }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        guard let ctx = NSGraphicsContext.current?.cgContext, let img = currentImage else { return }
        let rect = imageRect()

        ctx.saveGState()
        ctx.interpolationQuality = .high

        if fillBounds {
            // Modo Janela: preenche 100% da área sem faixa branca/preta (aspect-fill alinhado ao topo durante resize).
            let imgW = CGFloat(img.width)
            let imgH = CGFloat(img.height)
            if imgW > 0 && imgH > 0 {
                let scale = max(rect.width / imgW, rect.height / imgH)
                let drawW = imgW * scale
                let drawH = imgH * scale
                let drawRect = CGRect(
                    x: rect.minX,
                    y: rect.maxY - drawH,
                    width: drawW,
                    height: drawH
                )
                ctx.clip(to: rect)
                ctx.draw(img, in: drawRect)
            } else {
                ctx.draw(img, in: rect)
            }
        } else {
            // Modo viewport fixo: desenha moldura justa somente ao redor da página, sem sobrar fundo branco.
            ctx.setShadow(offset: CGSize(width: 0, height: -4), blur: 18, color: NSColor.black.withAlphaComponent(0.22).cgColor)
            let path = CGPath(roundedRect: rect, cornerWidth: 10, cornerHeight: 10, transform: nil)
            ctx.addPath(path)
            ctx.clip()
            ctx.draw(img, in: rect)
            ctx.setStrokeColor(NSColor.separatorColor.cgColor)
            ctx.setLineWidth(1)
            ctx.addPath(path)
            ctx.strokePath()
        }

        if isRecordingFlow, let webcamImage, webcamConfig.isVisible {
            var liveConfig = webcamConfig
            if liveConfig.shape == .cutout && !WebcamPersonSegmenter.hasAlphaChannel(webcamImage) {
                liveConfig.shape = .circle
            }
            WebcamOverlayRenderer.draw(
                in: ctx,
                rect: rect,
                image: webcamImage,
                config: liveConfig,
                borderHex: pointerConfig.hexColor
            )
        }

        if isRecordingFlow && pointerConfig.style != .hidden {
            let now = ProcessInfo.processInfo.systemUptime
            let ripples: [(point: CGPoint, progress: CGFloat)] = activeRipples.compactMap { item in
                let elapsed = now - item.startedAt
                guard elapsed >= 0 && elapsed <= 0.45 else { return nil }
                return (item.point, CGFloat(elapsed / 0.45))
            }
            PointerOverlayRenderer.draw(
                in: ctx,
                rect: rect,
                cssSize: cssSize,
                cssPoint: hoverCssPoint,
                isPressed: isMousePressed,
                clickRipples: ripples,
                config: pointerConfig
            )
        }

        ctx.restoreGState()
    }

    private func startRippleTimerIfNeeded() {
        guard rippleTimer == nil else { return }
        rippleTimer = Timer.scheduledTimer(withTimeInterval: 1.0 / 60.0, repeats: true) { [weak self] timer in
            guard let self else {
                timer.invalidate()
                return
            }
            let now = ProcessInfo.processInfo.systemUptime
            self.activeRipples.removeAll { now - $0.startedAt > 0.45 }
            self.needsDisplay = true
            if self.activeRipples.isEmpty {
                timer.invalidate()
                self.rippleTimer = nil
            }
        }
    }

    override func mouseMoved(with event: NSEvent) {
        guard let pt = toCssPoint(event) else {
            if hoverCssPoint != nil {
                hoverCssPoint = nil
                if isRecordingFlow {
                    onCursorSample?(.zero, false, false)
                    needsDisplay = true
                }
            }
            return
        }
        let cgPt = CGPoint(x: pt.0, y: pt.1)
        hoverCssPoint = cgPt
        let now = ProcessInfo.processInfo.systemUptime
        if now - lastMoveSentAt >= 0.04 {
            lastMoveSentAt = now
            onMouse?("mouseMoved", pt.0, pt.1, "none", 0)
        }
        if isRecordingFlow {
            onCursorSample?(cgPt, true, isMousePressed)
            needsDisplay = true
        }
    }

    override func mouseDragged(with event: NSEvent) {
        guard let pt = toCssPoint(event) else { return }
        let cgPt = CGPoint(x: pt.0, y: pt.1)
        hoverCssPoint = cgPt
        let now = ProcessInfo.processInfo.systemUptime
        if now - lastMoveSentAt >= 0.04 {
            lastMoveSentAt = now
            onMouse?("mouseMoved", pt.0, pt.1, "left", 0)
        }
        if isRecordingFlow {
            onCursorSample?(cgPt, true, true)
            needsDisplay = true
        }
    }

    override func mouseExited(with event: NSEvent) {
        hoverCssPoint = nil
        if isRecordingFlow {
            onCursorSample?(.zero, false, false)
            needsDisplay = true
        }
    }

    override func mouseDown(with event: NSEvent) {
        window?.makeFirstResponder(self)
        guard let pt = toCssPoint(event) else { return }
        let cgPt = CGPoint(x: pt.0, y: pt.1)
        hoverCssPoint = cgPt
        isMousePressed = true
        if isRecordingFlow {
            activeRipples.append((cgPt, ProcessInfo.processInfo.systemUptime))
            startRippleTimerIfNeeded()
            onRecordedClick?(cgPt)
            needsDisplay = true
        }
        onMouse?("mousePressed", pt.0, pt.1, "left", UInt32(max(1, event.clickCount)))
    }

    override func mouseUp(with event: NSEvent) {
        isMousePressed = false
        guard let pt = toCssPoint(event) else { return }
        let cgPt = CGPoint(x: pt.0, y: pt.1)
        hoverCssPoint = cgPt
        if isRecordingFlow {
            onCursorSample?(cgPt, true, false)
            needsDisplay = true
        }
        onMouse?("mouseReleased", pt.0, pt.1, "left", UInt32(max(1, event.clickCount)))
    }

    override func scrollWheel(with event: NSEvent) {
        guard let pt = toCssPoint(event) else { return }
        let dx = Double(-event.scrollingDeltaX) * (event.hasPreciseScrollingDeltas ? 1.0 : 12.0)
        let dy = Double(-event.scrollingDeltaY) * (event.hasPreciseScrollingDeltas ? 1.0 : 12.0)
        onWheel?(pt.0, pt.1, dx, dy)
    }

    override func keyDown(with event: NSEvent) {
        let chars = event.characters ?? ""
        let key = mapKey(event)
        onKey?("keyDown", chars, key)
    }

    override func keyUp(with event: NSEvent) {
        onKey?("keyUp", "", mapKey(event))
    }

    private func mapKey(_ event: NSEvent) -> String {
        switch event.keyCode {
        case 36: return "Enter"
        case 48: return "Tab"
        case 51: return "Backspace"
        case 53: return "Escape"
        case 123: return "ArrowLeft"
        case 124: return "ArrowRight"
        case 125: return "ArrowDown"
        case 126: return "ArrowUp"
        default: return event.charactersIgnoringModifiers ?? ""
        }
    }
}
