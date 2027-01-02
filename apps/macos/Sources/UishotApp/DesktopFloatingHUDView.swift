import AppKit
import SwiftUI

private final class DesktopHUDPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

@MainActor
final class DesktopFloatingHUDController: NSObject, NSWindowDelegate {
    private var panel: DesktopHUDPanel?
    private weak var cachedMainWindow: NSWindow?
    private var hostingView: NSHostingView<DesktopFloatingHUDView>?
    private var lastDisplayID: CGDirectDisplayID?
    private var anchoredBottomY: CGFloat?
    private var anchoredMidX: CGFloat?
    private var isProgrammaticResize = false

    private func resolveMainWindow() -> NSWindow? {
        if let cachedMainWindow, !cachedMainWindow.isSheet {
            return cachedMainWindow
        }
        let found = NSApp.windows.first { win in
            !(win is NSPanel) && win.canBecomeMain && win.contentView != nil
        }
        if let found {
            cachedMainWindow = found
        }
        return found
    }

    private func resolveScreen(for displayID: CGDirectDisplayID?) -> NSScreen {
        if let displayID {
            let key = NSDeviceDescriptionKey("NSScreenNumber")
            if let match = NSScreen.screens.first(where: { ($0.deviceDescription[key] as? CGDirectDisplayID) == displayID }) {
                return match
            }
        }
        return NSScreen.main ?? NSScreen.screens[0]
    }

    nonisolated func windowDidMove(_ notification: Notification) {
        MainActor.assumeIsolated {
            guard !isProgrammaticResize, let panel else { return }
            anchoredBottomY = panel.frame.minY
            anchoredMidX = panel.frame.midX
        }
    }

    func show(vm: StudioViewModel, displayID: CGDirectDisplayID?, hideMainWindow: Bool) {
        lastDisplayID = displayID
        if let mainWin = resolveMainWindow() {
            cachedMainWindow = mainWin
            if hideMainWindow {
                mainWin.orderOut(nil)
            }
        }

        if let panel, let hostingView {
            hostingView.rootView = DesktopFloatingHUDView(vm: vm)
            panel.orderFrontRegardless()
            recenterIfNeeded(displayID: displayID)
            return
        }

        let host = NSHostingView(rootView: DesktopFloatingHUDView(vm: vm))
        host.sizingOptions = []
        host.translatesAutoresizingMaskIntoConstraints = true
        host.autoresizingMask = [.width, .height]

        let fitting = host.fittingSize
        let initialSize = NSSize(width: max(360, ceil(fitting.width) + 20), height: max(68, ceil(fitting.height) + 12))

        let screen = resolveScreen(for: displayID)
        let startBottomY = screen.visibleFrame.minY + 28
        let startMidX = screen.visibleFrame.midX
        anchoredBottomY = startBottomY
        anchoredMidX = startMidX

        let origin = CGPoint(
            x: startMidX - initialSize.width / 2,
            y: startBottomY
        )

        let newPanel = DesktopHUDPanel(
            contentRect: NSRect(origin: origin, size: initialSize),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        newPanel.level = NSWindow.Level(rawValue: NSWindow.Level.statusBar.rawValue + 1)
        newPanel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        newPanel.isOpaque = false
        newPanel.backgroundColor = .clear
        newPanel.hasShadow = false
        newPanel.isMovableByWindowBackground = true
        newPanel.hidesOnDeactivate = false
        newPanel.sharingType = .none
        newPanel.delegate = self
        host.frame = NSRect(origin: .zero, size: initialSize)
        newPanel.contentView = host

        self.panel = newPanel
        self.hostingView = host
        newPanel.orderFrontRegardless()
    }

    func orderFrontIfVisible() {
        panel?.orderFrontRegardless()
    }

    func updateContentSize(_ size: CGSize, displayID: CGDirectDisplayID?) {
        guard let panel, size.width > 1, size.height > 1 else { return }
        if let displayID { lastDisplayID = displayID }
        let screen = resolveScreen(for: lastDisplayID)
        let targetW = min(max(280, screen.visibleFrame.width - 24), max(280, ceil(size.width) + 20))
        let targetH = min(max(64, screen.visibleFrame.height - 24), max(64, ceil(size.height) + 12))

        let anchorY = anchoredBottomY ?? (screen.visibleFrame.minY + 28)
        let anchorX = anchoredMidX ?? screen.visibleFrame.midX

        let minY = screen.visibleFrame.minY + 12
        let maxY = max(minY, screen.visibleFrame.maxY - targetH - 12)
        let newY = min(max(anchorY, minY), maxY)

        let minX = screen.visibleFrame.minX + 12
        let maxX = max(minX, screen.visibleFrame.maxX - targetW - 12)
        let newX = min(max(anchorX - targetW / 2, minX), maxX)

        let targetFrame = NSRect(x: newX, y: newY, width: targetW, height: targetH)
        let current = panel.frame
        if abs(current.width - targetFrame.width) > 0.5
            || abs(current.height - targetFrame.height) > 0.5
            || abs(current.minX - targetFrame.minX) > 0.5
            || abs(current.minY - targetFrame.minY) > 0.5 {
            isProgrammaticResize = true
            panel.setFrame(targetFrame, display: true, animate: false)
            hostingView?.frame = NSRect(origin: .zero, size: targetFrame.size)
            isProgrammaticResize = false
        }
    }

    func recenterIfNeeded(displayID: CGDirectDisplayID?) {
        guard let hostingView else { return }
        if let displayID { lastDisplayID = displayID }
        hostingView.layoutSubtreeIfNeeded()
        updateContentSize(hostingView.fittingSize, displayID: lastDisplayID)
    }

    func focusIfVisible() {
        panel?.makeKeyAndOrderFront(nil)
    }

    func hide(restoreMainWindow: Bool) {
        if let panel {
            panel.orderOut(nil)
            panel.close()
        }
        panel = nil
        hostingView = nil
        if restoreMainWindow {
            restoreMainWindowIfHidden()
        }
    }

    func restoreMainWindowIfHidden() {
        guard let mainWin = resolveMainWindow() else { return }
        if !mainWin.isVisible {
            mainWin.makeKeyAndOrderFront(nil)
        } else {
            mainWin.orderFront(nil)
        }
        NSApp.activate(ignoringOtherApps: true)
    }
}

private enum ActiveHUDPanel: Equatable {
    case mic
    case cam
    case pointer
}

struct DesktopFloatingHUDView: View {
    @Bindable var vm: StudioViewModel
    @State private var pulse = false
    @State private var activePanel: ActiveHUDPanel? = nil
    @State private var hexDraft = "#FF6543"

    private func scheduleRecenter() {
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(25))
            vm.recenterDesktopFloatingHUD()
        }
    }

    var body: some View {
        VStack(spacing: 8) {
            if let panel = activePanel {
                activePanelView(panel)
                    .transition(.opacity.combined(with: .move(edge: .bottom)))
            }

            if let feedback = vm.desktopHudFeedback {
                Label(feedback, systemImage: "checkmark.circle.fill")
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 12)
                    .frame(height: 28)
                    .background(
                        Capsule(style: .continuous)
                            .fill(Color.black.opacity(0.76))
                            .overlay(
                                Capsule(style: .continuous)
                                    .fill(Color.green.opacity(0.28))
                            )
                    )
                    .overlay(
                        Capsule(style: .continuous)
                            .strokeBorder(Color.green.opacity(0.5), lineWidth: 0.75)
                    )
                    .transition(.opacity.combined(with: .move(edge: .bottom)))
            }

            mainBar
                .padding(.horizontal, 10)
                .padding(.vertical, 7)
                .background(
                    Capsule(style: .continuous)
                        .fill(Color.black.opacity(0.62))
                        .background(.ultraThinMaterial, in: Capsule(style: .continuous))
                )
                .overlay(
                    Capsule(style: .continuous)
                        .strokeBorder(Color.white.opacity(0.16), lineWidth: 0.85)
                )
                .shadow(color: .black.opacity(0.38), radius: 18, y: 8)
                .fixedSize()
        }
        .fixedSize()
        .background(
            GeometryReader { geo in
                Color.clear
                    .onAppear {
                        vm.updateDesktopFloatingHUDSize(geo.size)
                    }
                    .onChange(of: geo.size) { _, newSize in
                        vm.updateDesktopFloatingHUDSize(newSize)
                    }
            }
        )
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
        .environment(\.colorScheme, .dark)
        .animation(.easeOut(duration: 0.16), value: vm.desktopHudFeedback)
        .animation(.easeOut(duration: 0.16), value: activePanel)
        .animation(.spring(response: 0.24, dampingFraction: 0.86), value: vm.isCountdownActive)
        .animation(.spring(response: 0.24, dampingFraction: 0.86), value: vm.isRecordingFlow)
        .animation(.spring(response: 0.24, dampingFraction: 0.86), value: vm.toolbarActionMode)
        .onChange(of: vm.toolbarActionMode) { _, mode in
            if mode == .capture {
                activePanel = nil
            }
            scheduleRecenter()
        }
        .onChange(of: vm.isCountdownActive) { _, active in
            if active {
                activePanel = nil
            }
            scheduleRecenter()
        }
        .onChange(of: vm.isRecordingFlow) { _, recording in
            if recording && activePanel != .pointer {
                activePanel = nil
            }
            scheduleRecenter()
        }
        .onChange(of: activePanel) { _, _ in
            scheduleRecenter()
        }
        .onChange(of: vm.isWebcamEnabled) { _, _ in
            scheduleRecenter()
        }
        .onChange(of: vm.isMicEnabled) { _, _ in
            scheduleRecenter()
        }
        .onChange(of: vm.pointerConfig.style) { _, _ in
            scheduleRecenter()
        }
    }

    @ViewBuilder
    private func activePanelView(_ panel: ActiveHUDPanel) -> some View {
        switch panel {
        case .mic:
            micPanelCard
        case .cam:
            camPanelCard
        case .pointer:
            pointerPanelCard
        }
    }

    private func hudFloatingCard<Content: View>(width: CGFloat, @ViewBuilder content: () -> Content) -> some View {
        content()
            .background(
                Button("") {
                    withAnimation(.easeOut(duration: 0.14)) {
                        activePanel = nil
                    }
                    scheduleRecenter()
                }
                .keyboardShortcut(.escape, modifiers: [])
                .opacity(0)
                .frame(width: 0, height: 0)
            )
            .padding(12)
            .frame(width: width, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(Color.black.opacity(0.76))
                    .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.16), lineWidth: 0.85)
            )
            .shadow(color: .black.opacity(0.42), radius: 20, y: 8)
            .fixedSize()
    }

    private func panelCloseButton() -> some View {
        HUDCardCloseButton {
            withAnimation(.easeOut(duration: 0.14)) {
                activePanel = nil
            }
            scheduleRecenter()
        }
    }

    private func webcamPreviewBox(width: CGFloat, height: CGFloat) -> some View {
        ZStack {
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(Color.white.opacity(0.08))

            if let camImage = vm.liveWebcamImage {
                Color.clear
                    .frame(width: width, height: height)
                    .overlay {
                        Image(decorative: camImage, scale: 1.0)
                            .resizable()
                            .scaledToFill()
                            .scaleEffect(x: vm.webcamConfig.mirrorHorizontally ? -1 : 1, y: 1)
                    }
                    .clipped()
            } else if let warn = vm.cameraWarning {
                VStack(spacing: 5) {
                    Image(systemName: "video.slash")
                        .font(.system(size: 16, weight: .light))
                        .foregroundStyle(.red)
                    Text(warn)
                        .font(.system(size: 10))
                        .foregroundStyle(.white.opacity(0.72))
                        .multilineTextAlignment(.center)
                        .lineLimit(3)
                }
                .padding(8)
            } else {
                VStack(spacing: 6) {
                    ProgressView()
                        .controlSize(.small)
                    Text("Iniciando câmera…")
                        .font(.system(size: 10.5))
                        .foregroundStyle(.white.opacity(0.72))
                }
            }
        }
        .frame(width: width, height: height)
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(Color.white.opacity(0.14), lineWidth: 0.75)
        )
    }

    private var micPanelCard: some View {
        hudFloatingCard(width: 248) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 8) {
                    Text("Microfone")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.white)
                    Spacer()
                    Toggle(
                        "",
                        isOn: Binding(
                            get: { vm.isMicEnabled },
                            set: { vm.setMicEnabled($0) }
                        )
                    )
                    .labelsHidden()
                    .toggleStyle(.switch)
                    .controlSize(.mini)
                    panelCloseButton()
                }

                if vm.isMicEnabled {
                    HStack(spacing: 6) {
                        Picker(
                            "Dispositivo",
                            selection: Binding(
                                get: { vm.selectedMicId },
                                set: { vm.selectMic(id: $0) }
                            )
                        ) {
                            Text("Microfone padrão").tag("default")
                            ForEach(vm.audioInputDevices) { device in
                                Text(device.name).tag(device.id)
                            }
                        }
                        .labelsHidden()
                        .controlSize(.small)

                        Button {
                            vm.refreshAudioInputDevices()
                        } label: {
                            Image(systemName: "arrow.clockwise")
                                .font(.system(size: 11, weight: .medium))
                                .foregroundStyle(.white.opacity(0.85))
                                .frame(width: 24, height: 24)
                                .background(Circle().fill(Color.white.opacity(0.10)))
                        }
                        .buttonStyle(.plain)
                        .help("Atualizar microfones")
                    }
                }

                Divider()
                    .background(Color.white.opacity(0.14))

                HStack(spacing: 8) {
                    VStack(alignment: .leading, spacing: 1) {
                        Text("Áudio do sistema")
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(.white)
                        Text("Exclui o áudio do próprio uishot")
                            .font(.system(size: 9.5))
                            .foregroundStyle(.white.opacity(0.62))
                    }
                    Spacer()
                    Toggle(
                        "",
                        isOn: Binding(
                            get: { vm.isSystemAudioEnabled },
                            set: { vm.setSystemAudioEnabled($0) }
                        )
                    )
                    .labelsHidden()
                    .toggleStyle(.switch)
                    .controlSize(.mini)
                    .disabled(vm.isRecordingFlow)
                }
            }
        }
    }

    private var camPanelCard: some View {
        hudFloatingCard(width: 256) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 8) {
                    Text("Webcam")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.white)
                    Spacer()
                    Toggle(
                        "",
                        isOn: Binding(
                            get: { vm.isWebcamEnabled },
                            set: { vm.setWebcamEnabled($0) }
                        )
                    )
                    .labelsHidden()
                    .toggleStyle(.switch)
                    .controlSize(.mini)
                    panelCloseButton()
                }

                if vm.isWebcamEnabled {
                    webcamPreviewBox(width: 232, height: 132)

                    HStack(spacing: 6) {
                        Picker(
                            "Dispositivo",
                            selection: Binding(
                                get: { vm.selectedCameraId },
                                set: { vm.selectCamera(id: $0) }
                            )
                        ) {
                            Text("Câmera padrão").tag("default")
                            ForEach(vm.cameraInputDevices) { device in
                                Text(device.name).tag(device.id)
                            }
                        }
                        .labelsHidden()
                        .controlSize(.small)

                        Button {
                            vm.refreshCameraInputDevices()
                        } label: {
                            Image(systemName: "arrow.clockwise")
                                .font(.system(size: 11, weight: .medium))
                                .foregroundStyle(.white.opacity(0.85))
                                .frame(width: 24, height: 24)
                                .background(Circle().fill(Color.white.opacity(0.10)))
                        }
                        .buttonStyle(.plain)
                        .help("Atualizar câmeras")
                    }

                    Toggle(
                        "Enquadramento automático",
                        isOn: Binding(
                            get: { vm.isWebcamAutoFramingEnabled },
                            set: { vm.setWebcamAutoFramingEnabled($0) }
                        )
                    )
                    .toggleStyle(.switch)
                    .controlSize(.mini)
                    .font(.system(size: 11.5))
                    .foregroundStyle(.white.opacity(0.9))
                    .help("Centraliza seu rosto automaticamente mantendo espaço confortável para cabeça e ombros.")
                }
            }
        }
    }

    private var pointerPanelCard: some View {
        hudFloatingCard(width: 300) {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("Apontador")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.white)
                    Spacer()
                    panelCloseButton()
                }

                HStack(spacing: 3) {
                    ForEach(PointerStyle.allCases) { style in
                        let selected = vm.pointerConfig.style == style
                        Button {
                            vm.pointerConfig.style = style
                        } label: {
                            Text(style.shortLabel)
                                .font(.system(size: 11, weight: selected ? .semibold : .medium))
                                .foregroundStyle(.white.opacity(selected ? 1.0 : 0.72))
                                .lineLimit(1)
                                .frame(maxWidth: .infinity)
                                .frame(height: 26)
                                .background {
                                    if selected {
                                        Capsule(style: .continuous)
                                            .fill(Color.uishotBrand)
                                    }
                                }
                                .contentShape(Capsule())
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(3)
                .background(Capsule(style: .continuous).fill(Color.white.opacity(0.10)))

                if vm.pointerConfig.style == .agent || vm.pointerConfig.style == .circle {
                    HStack(spacing: 7) {
                        ForEach(vm.pagePrimaryColors, id: \.self) { swatch in
                            Button {
                                vm.pointerConfig.hexColor = swatch
                                hexDraft = swatch
                            } label: {
                                Circle()
                                    .fill(PointerColorUtils.swiftUIColor(from: swatch))
                                    .frame(width: 20, height: 20)
                                    .overlay(
                                        Circle()
                                            .strokeBorder(
                                                vm.pointerConfig.hexColor == swatch ? Color.white : Color.white.opacity(0.22),
                                                lineWidth: vm.pointerConfig.hexColor == swatch ? 2 : 0.75
                                            )
                                    )
                            }
                            .buttonStyle(.plain)
                            .help(swatch)
                        }
                        Spacer(minLength: 0)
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
                        .font(.system(size: 11.5))
                }

                Toggle("Ocultar cursor do macOS", isOn: $vm.desktopHideSystemCursorInRecording)
                    .toggleStyle(.switch)
                    .controlSize(.mini)
                    .font(.system(size: 11.5))
                    .foregroundStyle(.white.opacity(0.9))
            }
        }
    }

    @ViewBuilder
    private var mainBar: some View {
        if let remaining = vm.captureCountdownRemaining {
            countdownBarContent(remaining: remaining)
        } else if vm.isRecordingFlow {
            recordingBarContent
        } else {
            idleQuickBarContent
        }
    }

    private func countdownBarContent(remaining: Int) -> some View {
        let total = max(1, vm.captureCountdownTotal)
        let progress = min(1, max(0, CGFloat(remaining) / CGFloat(total)))
        return HStack(spacing: 12) {
            ZStack {
                Circle()
                    .stroke(Color.white.opacity(0.18), lineWidth: 2.5)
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
                    .foregroundStyle(.white)
            }
            .padding(.leading, 2)

            Text(vm.captureCountdownIsRecording ? "Gravando em \(remaining)s" : "Capturando em \(remaining)s")
                .font(.system(size: 12.5, weight: .semibold).monospacedDigit())
                .foregroundStyle(.white)

            Button {
                vm.cancelCaptureCountdown()
            } label: {
                Text("Cancelar")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 14)
                    .frame(height: 30)
                    .background(Capsule(style: .continuous).fill(Color.red))
                    .overlay(Capsule(style: .continuous).strokeBorder(Color.white.opacity(0.22), lineWidth: 0.75))
            }
            .buttonStyle(.plain)
            .help("Cancelar contagem regressiva")
        }
    }

    private var recordingBarContent: some View {
        HStack(spacing: 10) {
            HStack(spacing: 6) {
                Circle()
                    .fill(Color.red)
                    .frame(width: 8, height: 8)
                    .opacity(pulse ? 1.0 : 0.4)
                    .animation(.easeInOut(duration: 0.7).repeatForever(autoreverses: true), value: pulse)

                Text(FlowExporter.formatDuration(vm.recordingElapsed))
                    .font(.system(size: 12.5, weight: .semibold).monospacedDigit())
                    .foregroundStyle(.white)

                Text("· \(vm.recordedStepsCount) \(vm.recordedStepsCount == 1 ? "passo" : "passos")")
                    .font(.system(size: 11.5))
                    .foregroundStyle(.white.opacity(0.72))
            }
            .padding(.leading, 4)

            hudDivider

            Button {
                vm.toggleRecordingMicMute()
            } label: {
                let micOn = vm.isAudioRecordingActive && !vm.isRecordingMicMuted
                HStack(spacing: 4) {
                    Image(systemName: micOn ? "mic.fill" : "mic.slash")
                        .font(.system(size: 11.5))
                        .foregroundStyle(micOn ? Color.uishotBrand : .white.opacity(0.65))

                    if micOn {
                        HStack(spacing: 1.5) {
                            ForEach(0..<3, id: \.self) { bar in
                                let threshold = Float(bar + 1) * 0.22
                                let active = vm.micInputLevel >= threshold
                                RoundedRectangle(cornerRadius: 1, style: .continuous)
                                    .fill(active ? Color.uishotBrand : Color.white.opacity(0.24))
                                    .frame(width: 2.5, height: CGFloat(5 + bar * 3))
                            }
                        }
                    }
                }
                .padding(.horizontal, 8)
                .frame(height: 30)
                .background(Capsule(style: .continuous).fill(Color.white.opacity(0.10)))
            }
            .buttonStyle(.plain)
            .disabled(vm.selectedMicId.isEmpty)
            .help(vm.selectedMicId.isEmpty
                  ? "Microfone desativado"
                  : (vm.isRecordingMicMuted ? "Reativar microfone" : "Silenciar microfone"))

            if vm.isSystemAudioEnabled {
                Button {
                    vm.toggleRecordingSystemAudioMute()
                } label: {
                    let sysOn = vm.isSystemAudioRecordingActive && !vm.isRecordingSystemAudioMuted
                    Image(systemName: sysOn ? "speaker.wave.2.fill" : "speaker.slash")
                        .font(.system(size: 11.5))
                        .foregroundStyle(sysOn ? Color.cyan : .white.opacity(0.65))
                        .frame(width: 30, height: 30)
                        .background(Capsule(style: .continuous).fill(Color.white.opacity(0.10)))
                }
                .buttonStyle(.plain)
                .help(vm.isRecordingSystemAudioMuted ? "Reativar áudio do sistema" : "Silenciar áudio do sistema")
            }

            Button {
                vm.toggleRecordingWebcam()
            } label: {
                Image(systemName: vm.isWebcamActive ? "video.fill" : "video.slash.fill")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(vm.isWebcamActive ? Color.uishotBrand : .white.opacity(0.78))
                    .frame(width: 32, height: 30)
                    .background(Capsule(style: .continuous).fill(Color.white.opacity(vm.isWebcamActive ? 0.16 : 0.10)))
            }
            .buttonStyle(.plain)
            .help(vm.isWebcamActive ? "Desativar webcam" : "Ativar webcam")

            hudDivider

            Button {
                vm.markManualFlowStep()
            } label: {
                Label("Marcar tela", systemImage: "bookmark")
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(.white.opacity(0.92))
                    .padding(.horizontal, 10)
                    .frame(height: 30)
                    .background(Capsule(style: .continuous).fill(Color.white.opacity(0.10)))
            }
            .buttonStyle(.plain)
            .help("Marcar momento atual no fluxo (⌘K)")

            pointerPopoverButton

            Button {
                vm.stopFlowRecording()
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: "stop.fill")
                        .font(.system(size: 10.5))
                    Text("Parar")
                        .font(.system(size: 12, weight: .semibold))
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 14)
                .frame(height: 32)
                .background(Capsule(style: .continuous).fill(Color.red))
                .overlay(Capsule(style: .continuous).strokeBorder(Color.white.opacity(0.22), lineWidth: 0.75))
            }
            .buttonStyle(.plain)
            .help("Encerrar gravação e abrir ilha de edição")
        }
        .onAppear { pulse = true }
    }

    private var idleQuickBarContent: some View {
        HStack(spacing: 8) {
            Button {
                vm.exitDesktopFloatingHUD(restoreMainWindow: true)
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.88))
                    .frame(width: 30, height: 30)
                    .background(Circle().fill(Color.white.opacity(0.11)))
            }
            .buttonStyle(.plain)
            .help("Voltar para a janela do uishot")

            if let target = vm.desktopTarget {
                Button {
                    vm.exitDesktopFloatingHUD(restoreMainWindow: true, openPicker: true)
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: target.sfSymbolName)
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle(Color.uishotBrand)
                        Text(target.displayName)
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(.white.opacity(0.92))
                            .lineLimit(1)
                            .frame(maxWidth: 130, alignment: .leading)
                        Image(systemName: "chevron.up.chevron.down")
                            .font(.system(size: 9, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.55))
                    }
                    .padding(.horizontal, 10)
                    .frame(height: 30)
                    .background(Capsule(style: .continuous).fill(Color.white.opacity(0.10)))
                }
                .buttonStyle(.plain)
                .help("Trocar tela ou janela")
            }

            hudDivider

            // Seletor Print / Vídeo
            HStack(spacing: 2) {
                hudModeButton(.capture, icon: "camera", tooltip: "Modo Print")
                hudModeButton(.record, icon: "video", tooltip: "Modo Vídeo")
            }
            .padding(2)
            .frame(height: 30)
            .background(Capsule(style: .continuous).fill(Color.white.opacity(0.10)))

            if vm.toolbarActionMode == .capture {
                // Escala 1x / 2x / 3x
                HStack(spacing: 2) {
                    scaleButton(1)
                    scaleButton(2)
                    scaleButton(3)
                }
                .padding(2)
                .frame(height: 30)
                .background(Capsule(style: .continuous).fill(Color.white.opacity(0.10)))

                timerMenuButton

                Button {
                    vm.toggleRegionSelectionMode()
                } label: {
                    Image(systemName: "rectangle.dashed")
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(vm.isRegionSelectionMode ? .white : .white.opacity(0.75))
                        .frame(width: 30, height: 30)
                        .background(
                            Capsule(style: .continuous)
                                .fill(vm.isRegionSelectionMode ? Color.uishotBrand : Color.white.opacity(0.10))
                        )
                }
                .buttonStyle(.plain)
                .help(vm.isRegionSelectionMode ? "Sair da seleção de área (Esc)" : "Capturar área selecionada")

                Button {
                    vm.desktopShowSystemCursorInShot.toggle()
                } label: {
                    Image(systemName: "cursorarrow")
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(vm.desktopShowSystemCursorInShot ? .white : .white.opacity(0.58))
                        .frame(width: 30, height: 30)
                        .background(
                            Capsule(style: .continuous)
                                .fill(vm.desktopShowSystemCursorInShot ? Color.uishotBrand : Color.white.opacity(0.10))
                        )
                }
                .buttonStyle(.plain)
                .help(vm.desktopShowSystemCursorInShot ? "Cursor do macOS visível no print" : "Cursor do macOS oculto no print")

                Button {
                    vm.startCapture()
                } label: {
                    HStack(spacing: 6) {
                        if vm.isBusy {
                            ProgressView()
                                .controlSize(.small)
                        } else {
                            Text("Capturar")
                                .font(.system(size: 12.5, weight: .semibold))
                        }
                    }
                    .foregroundStyle(.white)
                    .padding(.horizontal, 15)
                    .frame(minWidth: 88, minHeight: 32, maxHeight: 32)
                    .background(Capsule(style: .continuous).fill(Color.uishotBrand))
                    .overlay(Capsule(style: .continuous).strokeBorder(Color.white.opacity(0.24), lineWidth: 0.75))
                }
                .buttonStyle(.plain)
                .disabled(vm.isBusy)
                .help(vm.isRegionSelectionMode ? "Capturar área selecionada" : "Capturar tela inteira e salvar na sessão")
            } else {
                Menu {
                    ForEach(RecordingQuality.allCases) { quality in
                        Button {
                            vm.setRecordingQuality(quality)
                        } label: {
                            if vm.recordingQuality == quality {
                                Label(quality.label, systemImage: "checkmark")
                            } else {
                                Text(quality.label)
                            }
                        }
                    }
                } label: {
                    HStack(spacing: 4) {
                        Text(vm.recordingQuality.label)
                            .font(.system(size: 11.5, weight: .medium))
                        Image(systemName: "chevron.down")
                            .font(.system(size: 8.5, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.6))
                    }
                    .foregroundStyle(.white.opacity(0.92))
                    .padding(.horizontal, 10)
                    .frame(height: 30)
                    .background(Capsule(style: .continuous).fill(Color.white.opacity(0.10)))
                }
                .tint(.white)
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize()
                .help(vm.recordingQuality.tooltip)

                micPopoverButton
                camPopoverButton
                pointerPopoverButton
                timerMenuButton

                Button {
                    vm.startFlowRecording()
                } label: {
                    Text("Gravar")
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 15)
                        .frame(minWidth: 84, minHeight: 32, maxHeight: 32)
                        .background(Capsule(style: .continuous).fill(Color.uishotBrand))
                        .overlay(Capsule(style: .continuous).strokeBorder(Color.white.opacity(0.24), lineWidth: 0.75))
                }
                .buttonStyle(.plain)
                .help("Iniciar gravação da tela inteira")
            }
        }
    }

    private var timerMenuButton: some View {
        Menu {
            ForEach(CaptureTimerDelay.allCases) { delay in
                Button {
                    vm.setCaptureTimerDelay(delay)
                } label: {
                    if vm.captureTimerDelay == delay {
                        Label(delay.menuLabel, systemImage: "checkmark")
                    } else {
                        Text(delay.menuLabel)
                    }
                }
            }
        } label: {
            HStack(spacing: 4) {
                Image(systemName: "timer")
                    .font(.system(size: 11.5, weight: .medium))
                if vm.captureTimerDelay != .off {
                    Text(vm.captureTimerDelay.shortLabel)
                        .font(.system(size: 11, weight: .semibold).monospacedDigit())
                }
            }
            .foregroundStyle(vm.captureTimerDelay == .off ? .white.opacity(0.75) : .white)
            .padding(.horizontal, vm.captureTimerDelay == .off ? 8 : 9)
            .frame(height: 30)
            .background(
                Capsule(style: .continuous)
                    .fill(vm.captureTimerDelay == .off ? Color.white.opacity(0.10) : Color.uishotBrand)
            )
        }
        .tint(.white)
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .help(vm.captureTimerDelay == .off
              ? "Temporizador desligado"
              : "Temporizador: \(vm.captureTimerDelay.menuLabel)")
    }

    private var hudDivider: some View {
        Rectangle()
            .fill(Color.white.opacity(0.16))
            .frame(width: 1, height: 18)
    }

    private func hudModeButton(_ mode: ToolbarActionMode, icon: String, tooltip: String) -> some View {
        let isSelected = vm.toolbarActionMode == mode
        return Button {
            vm.toolbarActionMode = mode
        } label: {
            Image(systemName: icon)
                .font(.system(size: 11.5, weight: isSelected ? .semibold : .medium))
                .foregroundStyle(.white.opacity(isSelected ? 1.0 : 0.65))
                .frame(width: 30, height: 26)
                .background {
                    if isSelected {
                        Capsule(style: .continuous)
                            .fill(Color.uishotBrand)
                    }
                }
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .help(tooltip)
    }

    private func scaleButton(_ value: Int) -> some View {
        let isSelected = vm.desktopScale == value
        return Button {
            vm.desktopScale = value
        } label: {
            Text("\(value)x")
                .font(.system(size: 11, weight: isSelected ? .semibold : .medium).monospacedDigit())
                .foregroundStyle(.white.opacity(isSelected ? 1.0 : 0.65))
                .frame(width: 28, height: 26)
                .background {
                    if isSelected {
                        Capsule(style: .continuous)
                            .fill(Color.uishotBrand)
                    }
                }
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
    }

    private var micPopoverButton: some View {
        let isOpen = activePanel == .mic
        return Button {
            vm.refreshAudioInputDevices()
            activePanel = isOpen ? nil : .mic
        } label: {
            HStack(spacing: 4) {
                Image(systemName: vm.isMicEnabled ? "mic.fill" : "mic.slash")
                    .font(.system(size: 11.5))
                    .foregroundStyle(isOpen ? .white : (vm.isMicEnabled ? Color.uishotBrand : .white.opacity(0.65)))
                Image(systemName: "chevron.up")
                    .font(.system(size: 8.5, weight: .semibold))
                    .foregroundStyle(isOpen ? .white.opacity(0.85) : .white.opacity(0.55))
                    .rotationEffect(.degrees(isOpen ? 180 : 0))
            }
            .padding(.horizontal, 9)
            .frame(height: 30)
            .background(
                Capsule(style: .continuous)
                    .fill(isOpen ? Color.uishotBrand : Color.white.opacity(0.10))
            )
        }
        .buttonStyle(.plain)
        .help("Configurar microfone")
    }

    private var camPopoverButton: some View {
        let isOpen = activePanel == .cam
        return Button {
            vm.refreshCameraInputDevices()
            activePanel = isOpen ? nil : .cam
        } label: {
            HStack(spacing: 4) {
                Image(systemName: vm.isWebcamEnabled ? "video.fill" : "video.slash")
                    .font(.system(size: 11.5))
                    .foregroundStyle(isOpen ? .white : (vm.isWebcamEnabled ? Color.uishotBrand : .white.opacity(0.65)))
                Image(systemName: "chevron.up")
                    .font(.system(size: 8.5, weight: .semibold))
                    .foregroundStyle(isOpen ? .white.opacity(0.85) : .white.opacity(0.55))
                    .rotationEffect(.degrees(isOpen ? 180 : 0))
            }
            .padding(.horizontal, 9)
            .frame(height: 30)
            .background(
                Capsule(style: .continuous)
                    .fill(isOpen ? Color.uishotBrand : Color.white.opacity(0.10))
            )
        }
        .buttonStyle(.plain)
        .help("Configurar webcam e ver preview")
    }

    private var pointerPopoverButton: some View {
        let isOpen = activePanel == .pointer
        return Button {
            hexDraft = vm.pointerConfig.hexColor
            activePanel = isOpen ? nil : .pointer
        } label: {
            HStack(spacing: 5) {
                Circle()
                    .fill(PointerColorUtils.swiftUIColor(from: vm.pointerConfig.hexColor))
                    .frame(width: 9, height: 9)
                    .overlay(Circle().strokeBorder(Color.white.opacity(0.35), lineWidth: 0.75))
                Image(systemName: vm.pointerConfig.style.iconName)
                    .font(.system(size: 11.5))
                    .foregroundStyle(isOpen ? .white : .white.opacity(0.9))
            }
            .padding(.horizontal, 9)
            .frame(height: 30)
            .background(
                Capsule(style: .continuous)
                    .fill(isOpen ? Color.uishotBrand : Color.white.opacity(0.10))
            )
        }
        .buttonStyle(.plain)
        .help("Estilo e cor do ponteiro")
    }
}

private struct HUDCardCloseButton: View {
    let action: () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            Image(systemName: "xmark")
                .font(.system(size: 10, weight: .bold))
                .foregroundStyle(.white.opacity(isHovered ? 1.0 : 0.78))
                .frame(width: 24, height: 24)
                .background(Circle().fill(Color.white.opacity(isHovered ? 0.24 : 0.12)))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .highPriorityGesture(
            TapGesture().onEnded {
                action()
            }
        )
        .onHover { isHovered = $0 }
        .help("Fechar (Esc)")
    }
}
