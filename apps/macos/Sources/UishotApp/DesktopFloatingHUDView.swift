import AppKit
import SwiftUI

private final class DesktopHUDPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

@MainActor
final class DesktopFloatingHUDController {
    private var panel: DesktopHUDPanel?
    private weak var cachedMainWindow: NSWindow?
    private var hostingView: NSHostingView<DesktopFloatingHUDView>?
    private var lastDisplayID: CGDirectDisplayID?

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
        host.translatesAutoresizingMaskIntoConstraints = false
        let fitting = host.fittingSize
        let initialSize = NSSize(width: max(360, fitting.width), height: max(92, fitting.height))

        let screen = resolveScreen(for: displayID)
        let origin = CGPoint(
            x: screen.visibleFrame.midX - initialSize.width / 2,
            y: screen.visibleFrame.minY + 28
        )

        let newPanel = DesktopHUDPanel(
            contentRect: NSRect(origin: origin, size: initialSize),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        newPanel.level = .floating
        newPanel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        newPanel.isOpaque = false
        newPanel.backgroundColor = .clear
        newPanel.hasShadow = false
        newPanel.isMovableByWindowBackground = true
        newPanel.hidesOnDeactivate = false
        newPanel.sharingType = .none
        newPanel.contentView = host

        self.panel = newPanel
        self.hostingView = host
        newPanel.orderFrontRegardless()
    }

    func recenterIfNeeded(displayID: CGDirectDisplayID?) {
        guard let panel, let hostingView else { return }
        if let displayID { lastDisplayID = displayID }
        hostingView.layoutSubtreeIfNeeded()
        let fitting = hostingView.fittingSize
        let newSize = NSSize(width: max(280, ceil(fitting.width)), height: max(84, ceil(fitting.height)))
        let current = panel.frame
        let screen = resolveScreen(for: lastDisplayID)
        let newMidX = current.midX
        var newX = newMidX - newSize.width / 2
        let minX = screen.visibleFrame.minX + 12
        let maxX = screen.visibleFrame.maxX - newSize.width - 12
        if maxX >= minX {
            newX = min(max(newX, minX), maxX)
        }
        let targetFrame = NSRect(x: newX, y: current.minY, width: newSize.width, height: newSize.height)
        if abs(current.width - targetFrame.width) > 1 || abs(current.height - targetFrame.height) > 1 || abs(current.minX - targetFrame.minX) > 1 {
            panel.setFrame(targetFrame, display: true, animate: true)
        }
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

struct DesktopFloatingHUDView: View {
    @Bindable var vm: StudioViewModel
    @State private var pulse = false
    @State private var showMicPopover = false
    @State private var showCamPopover = false
    @State private var showPointerPopover = false
    @State private var hexDraft = "#FF6543"

    var body: some View {
        VStack(spacing: 8) {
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
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
        .environment(\.colorScheme, .dark)
        .animation(.easeOut(duration: 0.18), value: vm.desktopHudFeedback)
        .animation(.spring(response: 0.24, dampingFraction: 0.86), value: vm.isRecordingFlow)
        .animation(.spring(response: 0.24, dampingFraction: 0.86), value: vm.toolbarActionMode)
        .onChange(of: vm.toolbarActionMode) { _, _ in
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(30))
                vm.recenterDesktopFloatingHUD()
            }
        }
        .onChange(of: vm.isRecordingFlow) { _, _ in
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(30))
                vm.recenterDesktopFloatingHUD()
            }
        }
    }

    @ViewBuilder
    private var mainBar: some View {
        if vm.isRecordingFlow {
            recordingBarContent
        } else {
            idleQuickBarContent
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
                // Escala 1x / 2x
                HStack(spacing: 2) {
                    scaleButton(1)
                    scaleButton(2)
                }
                .padding(2)
                .frame(height: 30)
                .background(Capsule(style: .continuous).fill(Color.white.opacity(0.10)))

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
                .help("Capturar tela inteira e salvar na sessão")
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
        Button {
            vm.refreshAudioInputDevices()
            showMicPopover.toggle()
        } label: {
            HStack(spacing: 4) {
                Image(systemName: vm.isMicEnabled ? "mic.fill" : "mic.slash")
                    .font(.system(size: 11.5))
                    .foregroundStyle(vm.isMicEnabled ? Color.uishotBrand : .white.opacity(0.65))
                Image(systemName: "chevron.down")
                    .font(.system(size: 8.5, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.55))
            }
            .padding(.horizontal, 9)
            .frame(height: 30)
            .background(Capsule(style: .continuous).fill(Color.white.opacity(0.10)))
        }
        .buttonStyle(.plain)
        .help("Configurar microfone")
        .popover(isPresented: $showMicPopover, arrowEdge: .top) {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("Microfone")
                        .font(.system(size: 12, weight: .semibold))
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
                }

                if vm.isMicEnabled {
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

                    Button("Atualizar lista") {
                        vm.refreshAudioInputDevices()
                    }
                    .font(.system(size: 11))
                    .buttonStyle(.plain)
                    .foregroundStyle(Color.uishotAccent)
                }
            }
            .padding(12)
            .frame(width: 230)
        }
    }

    private var camPopoverButton: some View {
        Button {
            vm.refreshCameraInputDevices()
            showCamPopover.toggle()
        } label: {
            HStack(spacing: 4) {
                Image(systemName: vm.isWebcamEnabled ? "video.fill" : "video.slash")
                    .font(.system(size: 11.5))
                    .foregroundStyle(vm.isWebcamEnabled ? Color.uishotBrand : .white.opacity(0.65))
                Image(systemName: "chevron.down")
                    .font(.system(size: 8.5, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.55))
            }
            .padding(.horizontal, 9)
            .frame(height: 30)
            .background(Capsule(style: .continuous).fill(Color.white.opacity(0.10)))
        }
        .buttonStyle(.plain)
        .help("Configurar webcam")
        .popover(isPresented: $showCamPopover, arrowEdge: .top) {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("Webcam")
                        .font(.system(size: 12, weight: .semibold))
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
                }

                if vm.isWebcamEnabled {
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

                    Button("Atualizar lista") {
                        vm.refreshCameraInputDevices()
                    }
                    .font(.system(size: 11))
                    .buttonStyle(.plain)
                    .foregroundStyle(Color.uishotAccent)
                }
            }
            .padding(12)
            .frame(width: 230)
        }
    }

    private var pointerPopoverButton: some View {
        Button {
            hexDraft = vm.pointerConfig.hexColor
            showPointerPopover.toggle()
        } label: {
            HStack(spacing: 5) {
                Circle()
                    .fill(PointerColorUtils.swiftUIColor(from: vm.pointerConfig.hexColor))
                    .frame(width: 9, height: 9)
                Image(systemName: vm.pointerConfig.style.iconName)
                    .font(.system(size: 11.5))
                    .foregroundStyle(.white.opacity(0.9))
            }
            .padding(.horizontal, 9)
            .frame(height: 30)
            .background(Capsule(style: .continuous).fill(Color.white.opacity(0.10)))
        }
        .buttonStyle(.plain)
        .help("Estilo e cor do ponteiro")
        .popover(isPresented: $showPointerPopover, arrowEdge: .top) {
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

                Toggle("Ocultar cursor do macOS", isOn: $vm.desktopHideSystemCursorInRecording)
                    .toggleStyle(.switch)
                    .controlSize(.mini)
                    .font(.system(size: 11))
            }
            .padding(12)
            .frame(width: 248)
        }
    }
}
