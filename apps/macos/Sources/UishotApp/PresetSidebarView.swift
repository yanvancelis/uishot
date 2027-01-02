import AppKit
import CoreGraphics
import UishotFFI
import SwiftUI

struct PresetSidebarView: View {
    @Bindable var vm: StudioViewModel
    @State private var widthDraft: String = ""
    @State private var heightDraft: String = ""

    var body: some View {
        Group {
            if vm.toolbarActionMode == .record {
                RecordingSidebarContent(vm: vm)
            } else if vm.captureChannel == .desktop {
                DesktopCaptureSidebarContent(vm: vm)
            } else {
                captureSidebarContent
            }
        }
        .modifier(SidebarSurfaceModifier())
    }

    private var captureSidebarContent: some View {
        VStack(alignment: .leading, spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    // Presets por finalidade
                    PurposePresetSectionView(vm: vm)

                    // Escala
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(spacing: 3) {
                            Text("Escala")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(.secondary)
                            InfoTooltipIcon(text: "1x usa resolução padrão (arquivos menores).\n2x é o padrão de telas Retina.\n3x é ideal para telas Super Retina e impressão.")
                        }
                        .padding(.horizontal, 8)

                        ScaleSegmentedControl(
                            selection: Binding(
                                get: { vm.scale },
                                set: { vm.setScale($0) }
                            )
                        )
                        .padding(.horizontal, 8)
                    }

                    // Tema
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Tema")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 8)
                            .padding(.bottom, 4)

                        SidebarCheckRow(
                            isChecked: vm.selectedThemes.contains("light"),
                            icon: "sun.max",
                            title: "Claro",
                            trailing: nil
                        ) {
                            vm.toggleTheme("light")
                        }

                        SidebarCheckRow(
                            isChecked: vm.selectedThemes.contains("dark"),
                            icon: "moon",
                            title: "Escuro",
                            trailing: nil
                        ) {
                            vm.toggleTheme("dark")
                        }
                    }

                    // Dispositivos principais
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Dispositivos")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 8)
                            .padding(.bottom, 4)

                        SidebarCheckRow(
                            isChecked: vm.windowDeviceEnabled,
                            icon: "macwindow",
                            title: "Janela",
                            trailing: "\(Int(vm.windowViewportSize.width))×\(Int(vm.windowViewportSize.height))"
                        ) {
                            vm.toggleWindowDevice()
                        }

                        ForEach(vm.primaryPresets, id: \.id) { preset in
                            SidebarCheckRow(
                                isChecked: vm.selectedPresetIds.contains(preset.id),
                                icon: iconName(for: preset.id),
                                title: vm.deviceLabel(for: preset.id),
                                trailing: "\(preset.width)"
                            ) {
                                vm.togglePreset(preset.id)
                            }
                        }

                        SidebarCheckRow(
                            isChecked: vm.customEnabled,
                            icon: "aspectratio",
                            title: "Personalizado",
                            trailing: "\(vm.customWidth)×\(vm.customHeight)"
                        ) {
                            vm.toggleCustomDevice()
                        }

                        if vm.customEnabled {
                            let resolved = vm.customResolved
                            VStack(alignment: .leading, spacing: 8) {
                                Picker(
                                    "Proporção",
                                    selection: Binding(
                                        get: { vm.customRatio },
                                        set: { vm.selectCustomRatio($0) }
                                    )
                                ) {
                                    ForEach(AspectRatioPreset.allCases) { ratio in
                                        Text(ratio.rawValue).tag(ratio)
                                    }
                                }
                                .labelsHidden()
                                .pickerStyle(.menu)
                                .controlSize(.small)

                                HStack(spacing: 6) {
                                    TextField("L", text: $widthDraft)
                                        .textFieldStyle(.roundedBorder)
                                        .controlSize(.small)
                                        .monospacedDigit()
                                        .onSubmit { commitWidth() }
                                        .onChange(of: widthDraft) { _, newValue in
                                            if let parsed = Int(newValue.filter(\.isNumber)), parsed >= 240 {
                                                vm.setCustomWidth(parsed)
                                                heightDraft = "\(vm.customHeight)"
                                            }
                                        }

                                    Text("×")
                                        .font(.system(size: 11))
                                        .foregroundStyle(.secondary)

                                    TextField("A", text: $heightDraft)
                                        .textFieldStyle(.roundedBorder)
                                        .controlSize(.small)
                                        .monospacedDigit()
                                        .onSubmit { commitHeight() }
                                        .onChange(of: heightDraft) { _, newValue in
                                            if let parsed = Int(newValue.filter(\.isNumber)), parsed >= 240 {
                                                vm.setCustomHeight(parsed)
                                                widthDraft = "\(vm.customWidth)"
                                            }
                                        }
                                }

                                Text("Escala auto \(resolved.scaleLabel) · viewport \(resolved.cssWidth)×\(resolved.cssHeight)")
                                    .font(.system(size: 10.5))
                                    .foregroundStyle(.secondary)
                                    .monospacedDigit()
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 8)
                            .background(
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .fill(Color.primary.opacity(0.055))
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .strokeBorder(Color.primary.opacity(0.09), lineWidth: 0.75)
                            )
                            .padding(.horizontal, 6)
                            .padding(.top, 2)
                        }
                    }

                    // Área de captura
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 3) {
                            Text("Área")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(.secondary)
                            InfoTooltipIcon(text: "Por padrão captura apenas a tela visível. Ative Página inteira para capturar toda a altura vertical.")
                        }
                        .padding(.horizontal, 8)
                        .padding(.bottom, 4)

                        SidebarCheckRow(
                            isChecked: vm.fullPage,
                            icon: "arrow.up.and.down.text.horizontal",
                            title: "Página inteira",
                            trailing: nil
                        ) {
                            vm.fullPage.toggle()
                        }
                        .help("Por padrão captura apenas a tela visível. Ative para capturar toda a altura vertical.")

                        SidebarCheckRow(
                            isChecked: vm.isRegionSelectionMode,
                            icon: "crop",
                            title: "Selecionar área",
                            trailing: vm.regionSelectionPixelSize.map { "\($0.width)×\($0.height)" }
                        ) {
                            vm.toggleRegionSelectionMode()
                        }
                        .disabled(!vm.canSelectRegion && !vm.isRegionSelectionMode)
                        .opacity((vm.canSelectRegion || vm.isRegionSelectionMode) ? 1.0 : 0.48)
                        .help("Arraste com o mouse sobre a página para recortar e capturar uma região específica (⌘⇧A).")
                    }

                    // Temporizador
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(spacing: 3) {
                            Text("Temporizador")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(.secondary)
                            InfoTooltipIcon(text: "Adia a captura para dar tempo de abrir menus, tooltips ou estados de hover antes do print.")
                        }
                        .padding(.horizontal, 8)

                        SidebarSegmentedControl(
                            options: CaptureTimerDelay.allCases,
                            selection: Binding(
                                get: { vm.captureTimerDelay },
                                set: { vm.setCaptureTimerDelay($0) }
                            ),
                            label: { $0.shortLabel },
                            fontSize: 12
                        )
                        .disabled(vm.isBusy || vm.isCountdownActive)
                        .padding(.horizontal, 8)
                    }

                    // Extras (quando ativados pela Barra de Menus)
                    if !vm.selectedExtraPresets.isEmpty {
                        VStack(alignment: .leading, spacing: 2) {
                            HStack {
                                Text("Extras")
                                    .font(.system(size: 11, weight: .semibold))
                                    .foregroundStyle(.secondary)
                                Spacer()
                                Button("Limpar") {
                                    vm.selectPrimaryDevices()
                                }
                                .buttonStyle(.plain)
                                .font(.system(size: 10.5))
                                .foregroundStyle(Color.uishotAccent)
                            }
                            .padding(.horizontal, 8)
                            .padding(.bottom, 4)

                            ForEach(vm.selectedExtraPresets, id: \.id) { preset in
                                SidebarCheckRow(
                                    isChecked: true,
                                    icon: "rectangle.dashed",
                                    title: preset.label,
                                    trailing: "\(preset.width)"
                                ) {
                                    vm.toggleExtraPreset(preset.id)
                                }
                            }
                        }
                    }
                }
                .padding(.horizontal, 10)
                .padding(.top, 12)
                .padding(.bottom, 16)
            }

            Divider()

            VStack(alignment: .leading, spacing: 2) {
                (Text("\(vm.jobCount) \(vm.jobCount == 1 ? "captura" : "capturas")")
                    .fontWeight(.medium)
                    .foregroundStyle(.primary)
                 + Text(" por vez")
                    .foregroundStyle(.secondary))
                    .font(.system(size: 11))

                if vm.shots.isEmpty && vm.sessions.isEmpty {
                    Text("Salvo automaticamente por sessão")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                } else if !vm.shots.isEmpty {
                    Button {
                        vm.openActiveSessionInLibrary()
                    } label: {
                        Text("\(vm.shots.count) na sessão · Ver sessão")
                            .font(.system(size: 11))
                            .foregroundStyle(Color.uishotAccent)
                            .lineLimit(1)
                    }
                    .buttonStyle(.plain)
                    .help("Abrir sessão na biblioteca (⌘G)")
                } else {
                    Button {
                        vm.openLibraryOverview()
                    } label: {
                        Text("\(vm.sessions.count) \(vm.sessions.count == 1 ? "sessão" : "sessões") · Ver biblioteca")
                            .font(.system(size: 11))
                            .foregroundStyle(Color.uishotAccent)
                            .lineLimit(1)
                    }
                    .buttonStyle(.plain)
                    .help("Abrir biblioteca de sessões (⌘G)")
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 18)
            .padding(.vertical, 12)
        }
        .onAppear {
            widthDraft = "\(vm.customWidth)"
            heightDraft = "\(vm.customHeight)"
        }
        .onChange(of: vm.customWidth) { _, newValue in
            if Int(widthDraft) != newValue { widthDraft = "\(newValue)" }
        }
        .onChange(of: vm.customHeight) { _, newValue in
            if Int(heightDraft) != newValue { heightDraft = "\(newValue)" }
        }
    }

    private func commitWidth() {
        let digits = widthDraft.filter(\.isNumber)
        if let val = Int(digits) {
            vm.setCustomWidth(val)
        }
        widthDraft = "\(vm.customWidth)"
        heightDraft = "\(vm.customHeight)"
    }

    private func commitHeight() {
        let digits = heightDraft.filter(\.isNumber)
        if let val = Int(digits) {
            vm.setCustomHeight(val)
        }
        widthDraft = "\(vm.customWidth)"
        heightDraft = "\(vm.customHeight)"
    }

    private func iconName(for presetId: String) -> String {
        switch presetId {
        case "mobile-app": return "iphone"
        case "tablet-app": return "ipad"
        case "desktop-app": return "desktopcomputer"
        default: return "rectangle"
        }
    }
}

private struct DesktopCaptureSidebarContent: View {
    @Bindable var vm: StudioViewModel

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    // Origem selecionada
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Origem")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 8)

                        DesktopSidebarTargetCard(vm: vm)
                            .padding(.horizontal, 8)
                    }

                    // Escala (1x / 2x / 3x)
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(spacing: 3) {
                            Text("Escala")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(.secondary)
                            InfoTooltipIcon(text: "1x gera arquivos menores em resolução lógica.\n2x captura na resolução nativa Retina (1:1 com a tela).\n3x aumenta para super-resolução (ideal para zoom e apresentações).")
                        }
                        .padding(.horizontal, 8)

                        SidebarSegmentedControl(
                            options: DesktopScaleOption.allCases,
                            selection: Binding(
                                get: { DesktopScaleOption(rawValue: vm.desktopScale) ?? .two },
                                set: { vm.desktopScale = $0.rawValue }
                            ),
                            label: { $0.label },
                            fontSize: 12
                        )
                        .padding(.horizontal, 8)
                    }

                    // Aparência da janela
                    if vm.desktopTarget?.isWindow != false {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("Aparência da janela")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(.secondary)
                                .padding(.horizontal, 8)

                            Toggle("Incluir sombra da janela", isOn: $vm.desktopIncludeWindowShadow)
                                .toggleStyle(.switch)
                                .controlSize(.mini)
                                .font(.system(size: 11.5))
                                .padding(.horizontal, 8)
                                .onChange(of: vm.desktopIncludeWindowShadow) { _, _ in
                                    vm.updateDesktopWindowPreviewSettings()
                                }

                            Toggle("Fundo opaco", isOn: $vm.desktopOpaqueWindowBackground)
                                .toggleStyle(.switch)
                                .controlSize(.mini)
                                .font(.system(size: 11.5))
                                .padding(.horizontal, 8)
                        }
                    }

                    // Cursor
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Cursor")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 8)

                        Toggle("Capturar cursor do sistema", isOn: $vm.desktopShowSystemCursorInShot)
                            .toggleStyle(.switch)
                            .controlSize(.mini)
                            .font(.system(size: 11.5))
                            .padding(.horizontal, 8)
                    }

                    if vm.desktopTarget != nil {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Área")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(.secondary)
                                .padding(.horizontal, 8)
                                .padding(.bottom, 4)

                            SidebarCheckRow(
                                isChecked: vm.isRegionSelectionMode,
                                icon: "crop",
                                title: "Selecionar área",
                                trailing: vm.regionSelectionPixelSize.map { "\($0.width)×\($0.height)" }
                            ) {
                                vm.toggleRegionSelectionMode()
                            }
                            .disabled(!vm.canSelectRegion && !vm.isRegionSelectionMode)
                            .opacity((vm.canSelectRegion || vm.isRegionSelectionMode) ? 1.0 : 0.48)
                            .help("Selecione uma área com o mouse para capturar ou copiar rapidamente (⌘⇧A).")
                        }
                    }

                    // Temporizador
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(spacing: 3) {
                            Text("Temporizador")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(.secondary)
                            InfoTooltipIcon(text: "Adia a captura para dar tempo de abrir menus, tooltips ou estados de hover antes do print.")
                        }
                        .padding(.horizontal, 8)

                        SidebarSegmentedControl(
                            options: CaptureTimerDelay.allCases,
                            selection: Binding(
                                get: { vm.captureTimerDelay },
                                set: { vm.setCaptureTimerDelay($0) }
                            ),
                            label: { $0.shortLabel },
                            fontSize: 12
                        )
                        .disabled(vm.isBusy || vm.isCountdownActive)
                        .padding(.horizontal, 8)
                    }
                }
                .padding(.horizontal, 10)
                .padding(.top, 12)
                .padding(.bottom, 16)
            }

            Divider()

            VStack(alignment: .leading, spacing: 2) {
                if let target = vm.desktopTarget {
                    Text(target.isDisplay ? "Tela inteira pronta para captura" : "Janela pronta para captura")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.primary)
                } else {
                    Text("Escolha uma janela ou tela")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }

                if !vm.sessions.isEmpty {
                    Button {
                        vm.openLibraryOverview()
                    } label: {
                        Text("\(vm.sessions.count) \(vm.sessions.count == 1 ? "sessão" : "sessões") · Ver biblioteca")
                            .font(.system(size: 11))
                            .foregroundStyle(Color.uishotAccent)
                            .lineLimit(1)
                    }
                    .buttonStyle(.plain)
                } else {
                    Text("Salvo automaticamente por sessão")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 18)
            .padding(.vertical, 12)
        }
    }
}

private enum DesktopScaleOption: Int, CaseIterable, Identifiable, Hashable {
    case one = 1
    case two = 2
    case three = 3

    var id: Int { rawValue }
    var label: String { "\(rawValue)x" }
}

private struct DesktopSidebarTargetCard: View {
    @Bindable var vm: StudioViewModel

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let target = vm.desktopTarget {
                HStack(spacing: 8) {
                    if let icon = target.icon {
                        Image(nsImage: icon)
                            .resizable()
                            .scaledToFit()
                            .frame(width: 24, height: 24)
                            .cornerRadius(5)
                    } else {
                        Image(systemName: target.sfSymbolName)
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(Color.uishotAccent)
                            .frame(width: 24, height: 24)
                            .background(
                                RoundedRectangle(cornerRadius: 6, style: .continuous)
                                    .fill(Color.uishotAccent.opacity(0.14))
                            )
                    }

                    VStack(alignment: .leading, spacing: 1) {
                        Text(target.displayName)
                            .font(.system(size: 12, weight: .semibold))
                            .lineLimit(1)
                        Text(target.subtitle)
                            .font(.system(size: 10.5).monospacedDigit())
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    Spacer(minLength: 0)
                }
            } else {
                Text("Nenhuma origem selecionada")
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
            }

            Button {
                vm.openDesktopPicker()
            } label: {
                Text("Trocar janela ou tela…")
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(.primary)
                    .frame(maxWidth: .infinity)
                    .frame(height: 28)
                    .background(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(Color.primary.opacity(0.08))
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .strokeBorder(Color.primary.opacity(0.10), lineWidth: 0.75)
                    )
            }
            .buttonStyle(.plain)

            if vm.desktopTarget?.isDisplay == true {
                Button {
                    vm.enterDesktopFloatingHUD(hideMainWindow: true)
                } label: {
                    Text("Abrir HUD flutuante")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity)
                        .frame(height: 28)
                        .background(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .fill(Color.uishotBrand)
                        )
                }
                .buttonStyle(.plain)
            }
        }
        .padding(10)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Color.primary.opacity(0.055))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.09), lineWidth: 0.75)
        )
    }
}

private struct RecordingSidebarContent: View {
    @Bindable var vm: StudioViewModel
    @State private var hexDraft: String = "#FF6543"

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    // Presets por finalidade (compacto)
                    PurposePresetSectionView(vm: vm, compact: true)

                    // Qualidade da gravação (mesmo padrão visual da Escala)
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(spacing: 3) {
                            Text("Qualidade")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(.secondary)
                            InfoTooltipIcon(text: "Web: 1x a 15 fps (mais leve para sites).\nAlta: 2x Retina a 20 fps (nitidez ideal).\nUltra: 2x Retina a 30 fps (definição máxima).")
                        }
                        .padding(.horizontal, 8)

                        SidebarSegmentedControl(
                            options: RecordingQuality.allCases,
                            selection: Binding(
                                get: { vm.recordingQuality },
                                set: { vm.setRecordingQuality($0) }
                            ),
                            label: { $0.label },
                            fontSize: 12,
                            tooltip: { $0.tooltip }
                        )
                        .disabled(vm.isRecordingFlow)
                        .padding(.horizontal, 8)
                    }

                    // Temporizador
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(spacing: 3) {
                            Text("Temporizador")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(.secondary)
                            InfoTooltipIcon(text: "Adia o início da gravação para você se preparar antes do primeiro quadro.")
                        }
                        .padding(.horizontal, 8)

                        SidebarSegmentedControl(
                            options: CaptureTimerDelay.allCases,
                            selection: Binding(
                                get: { vm.captureTimerDelay },
                                set: { vm.setCaptureTimerDelay($0) }
                            ),
                            label: { $0.shortLabel },
                            fontSize: 12
                        )
                        .disabled(vm.isRecordingFlow || vm.isCountdownActive)
                        .padding(.horizontal, 8)
                    }

                    // Webcam (switch nativo HIG + revelação progressiva)
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text("Webcam")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(.secondary)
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
                        .padding(.horizontal, 8)

                        if vm.isWebcamEnabled {
                            HStack(spacing: 6) {
                                Picker(
                                    "",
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

                                SidebarIconCircleButton(
                                    systemName: "arrow.clockwise",
                                    tooltip: "Atualizar câmeras"
                                ) {
                                    vm.refreshCameraInputDevices()
                                }
                            }
                            .padding(.horizontal, 8)

                            ZStack {
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .fill(Color.primary.opacity(0.06))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                                            .strokeBorder(Color.primary.opacity(0.09), lineWidth: 0.75)
                                    )

                                if let camImage = vm.liveWebcamImage {
                                    SidebarWebcamPreviewView(
                                        image: camImage,
                                        mirrorHorizontally: vm.webcamConfig.mirrorHorizontally
                                    )
                                } else if let warn = vm.cameraWarning {
                                    VStack(spacing: 4) {
                                        Image(systemName: "video.slash")
                                            .font(.system(size: 18, weight: .light))
                                            .foregroundStyle(.red)
                                        Text(warn)
                                            .font(.system(size: 10))
                                            .foregroundStyle(.secondary)
                                            .multilineTextAlignment(.center)
                                            .lineLimit(3)
                                    }
                                    .padding(10)
                                } else {
                                    VStack(spacing: 6) {
                                        ProgressView()
                                            .controlSize(.small)
                                        Text("Iniciando câmera…")
                                            .font(.system(size: 10.5))
                                            .foregroundStyle(.secondary)
                                    }
                                }
                            }
                            .frame(height: 124)
                            .padding(.horizontal, 8)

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
                            .padding(.horizontal, 8)
                            .help("Centraliza seu rosto automaticamente mantendo espaço confortável para cabeça e ombros.")
                        }
                    }

                    // Microfone (switch nativo HIG + revelação progressiva)
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text("Microfone")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(.secondary)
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
                        .padding(.horizontal, 8)

                        if vm.isMicEnabled {
                            HStack(spacing: 6) {
                                Picker(
                                    "",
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

                                SidebarIconCircleButton(
                                    systemName: "arrow.clockwise",
                                    tooltip: "Atualizar microfones"
                                ) {
                                    vm.refreshAudioInputDevices()
                                }
                            }
                            .padding(.horizontal, 8)

                            Picker("Idioma", selection: $vm.transcriptLocale) {
                                ForEach(TranscriptLocale.allCases) { loc in
                                    Text(loc.label).tag(loc)
                                }
                            }
                            .controlSize(.small)
                            .padding(.horizontal, 8)
                        }
                    }

                    // Áudio do sistema (ScreenCaptureKit, exclui o próprio uishot)
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            HStack(spacing: 3) {
                                Text("Áudio do sistema")
                                    .font(.system(size: 11, weight: .semibold))
                                    .foregroundStyle(.secondary)
                                InfoTooltipIcon(text: "Captura o som de outros aplicativos via ScreenCaptureKit (macOS 14+), excluindo automaticamente o áudio do próprio uishot.")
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
                        .padding(.horizontal, 8)

                        if vm.isSystemAudioEnabled && vm.captureChannel == .browser {
                            Text("Disponível no modo Tela e Janela")
                                .font(.system(size: 10))
                                .foregroundStyle(.secondary)
                                .padding(.horizontal, 8)
                        }
                        if let warn = vm.systemAudioWarning {
                            Text(warn)
                                .font(.system(size: 10))
                                .foregroundStyle(.orange)
                                .padding(.horizontal, 8)
                        }
                    }

                    // Apontador do mouse
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Apontador")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 8)

                        LazyVGrid(
                            columns: [GridItem(.flexible(), spacing: 6), GridItem(.flexible(), spacing: 6)],
                            spacing: 6
                        ) {
                            ForEach(PointerStyle.allCases) { style in
                                SidebarPointerStyleButton(
                                    style: style,
                                    isSelected: vm.pointerConfig.style == style
                                ) {
                                    vm.pointerConfig.style = style
                                }
                            }
                        }
                        .padding(.horizontal, 8)

                        if vm.pointerConfig.style == .agent || vm.pointerConfig.style == .circle {
                            VStack(alignment: .leading, spacing: 6) {
                                HStack {
                                    Text(vm.hasExtractedPageColors ? "Cores da página" : "Cor (HEX)")
                                        .font(.system(size: 10.5, weight: .medium))
                                        .foregroundStyle(.secondary)
                                    Spacer()
                                    if vm.captureChannel == .browser && vm.isLiveActive {
                                        SidebarIconCircleButton(
                                            systemName: "eyedropper",
                                            tooltip: "Recapturar cores da página"
                                        ) {
                                            vm.refreshPagePrimaryColors()
                                        }
                                    }
                                }

                                HStack(spacing: 6) {
                                    ForEach(vm.pagePrimaryColors, id: \.self) { swatch in
                                        let isActive = vm.pointerConfig.hexColor.uppercased() == swatch
                                        Button {
                                            vm.pointerConfig.hexColor = swatch
                                            hexDraft = swatch
                                        } label: {
                                            Circle()
                                                .fill(PointerColorUtils.swiftUIColor(from: swatch))
                                                .frame(width: 20, height: 20)
                                                .overlay(
                                                    Circle()
                                                        .strokeBorder(Color.white, lineWidth: isActive ? 2 : 0)
                                                )
                                                .overlay(
                                                    Circle()
                                                        .strokeBorder(Color.primary.opacity(isActive ? 0.5 : 0.14), lineWidth: 1)
                                                )
                                        }
                                        .buttonStyle(.plain)
                                        .help(swatch)
                                    }
                                }

                                HStack(spacing: 6) {
                                    TextField("#FF6543", text: $hexDraft)
                                        .textFieldStyle(.roundedBorder)
                                        .controlSize(.small)
                                        .font(.system(size: 11))
                                        .onChange(of: hexDraft) { _, newValue in
                                            if let normalized = PointerColorUtils.normalizeHex(newValue) {
                                                vm.pointerConfig.hexColor = normalized
                                            }
                                        }

                                    ColorPicker(
                                        "",
                                        selection: Binding(
                                            get: { PointerColorUtils.swiftUIColor(from: vm.pointerConfig.hexColor) },
                                            set: { color in
                                                let hex = PointerColorUtils.hex(from: color)
                                                vm.pointerConfig.hexColor = hex
                                                hexDraft = hex
                                            }
                                        ),
                                        supportsOpacity: false
                                    )
                                    .labelsHidden()
                                }
                            }
                            .padding(.horizontal, 8)
                        }

                        if vm.pointerConfig.style == .agent {
                            TextField("Etiqueta (ex: uishot)", text: $vm.pointerConfig.badgeText)
                                .textFieldStyle(.roundedBorder)
                                .controlSize(.small)
                                .padding(.horizontal, 8)
                        }

                        if vm.pointerConfig.style != .hidden {
                            SidebarSegmentedControl(
                                options: PointerSize.allCases,
                                selection: $vm.pointerConfig.size,
                                label: { $0.label },
                                fontSize: 12
                            )
                            .padding(.horizontal, 8)

                            Toggle("Onda no clique", isOn: $vm.pointerConfig.showClickRipple)
                                .toggleStyle(.switch)
                                .controlSize(.mini)
                                .font(.system(size: 11.5))
                                .padding(.horizontal, 8)
                        }
                    }

                    // Enquadramento rápido (Web) ou Origem da tela (Desktop)
                    if vm.captureChannel == .desktop {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("Origem da tela")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(.secondary)
                                .padding(.horizontal, 8)

                            DesktopSidebarTargetCard(vm: vm)
                                .padding(.horizontal, 8)

                            Toggle("Ocultar cursor do macOS", isOn: $vm.desktopHideSystemCursorInRecording)
                                .toggleStyle(.switch)
                                .controlSize(.mini)
                                .font(.system(size: 11.5))
                                .padding(.horizontal, 8)
                        }
                    } else {
                        VStack(alignment: .leading, spacing: 6) {
                            Text("Enquadramento")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(.secondary)
                                .padding(.horizontal, 8)

                            LazyVGrid(
                                columns: [GridItem(.flexible(), spacing: 6), GridItem(.flexible(), spacing: 6)],
                                spacing: 6
                            ) {
                                viewportButton(id: "window", label: "Janela", icon: "macwindow") {
                                    vm.selectWindowPreview()
                                }
                                viewportButton(id: "mobile-app", label: "Mobile", icon: "iphone") {
                                    vm.selectPreviewPreset("mobile-app")
                                }
                                viewportButton(id: "tablet-app", label: "Tablet", icon: "ipad") {
                                    vm.selectPreviewPreset("tablet-app")
                                }
                                viewportButton(id: "desktop-app", label: "Desktop", icon: "desktopcomputer") {
                                    vm.selectPreviewPreset("desktop-app")
                                }
                            }
                            .padding(.horizontal, 8)
                        }
                    }
                }
                .padding(.horizontal, 10)
                .padding(.top, 12)
                .padding(.bottom, 16)
            }

            Divider()

            VStack(alignment: .leading, spacing: 2) {
                if vm.isRecordingFlow {
                    HStack(spacing: 6) {
                        Circle()
                            .fill(Color.red)
                            .frame(width: 7, height: 7)
                        Text("Gravando \(FlowExporter.formatDuration(vm.recordingElapsed)) · \(vm.recordedStepsCount) \(vm.recordedStepsCount == 1 ? "passo" : "passos")")
                            .font(.system(size: 11, weight: .medium).monospacedDigit())
                    }
                } else if vm.captureChannel == .desktop {
                    Text(vm.canRecord ? "Pronto para gravar · ⌘⇧G" : "Escolha uma janela ou tela")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                } else {
                    Text(vm.isLiveActive ? "Pronto para gravar · ⌘⇧G" : "Abra um site para gravar")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }

                if !vm.sessions.isEmpty && !vm.isRecordingFlow {
                    Button {
                        vm.openLibraryOverview()
                    } label: {
                        Text("\(vm.sessions.count) \(vm.sessions.count == 1 ? "sessão" : "sessões") · Ver biblioteca")
                            .font(.system(size: 11))
                            .foregroundStyle(Color.uishotAccent)
                            .lineLimit(1)
                    }
                    .buttonStyle(.plain)
                } else if vm.lastRecordedFlow != nil && !vm.isRecordingFlow {
                    Button("Abrir último fluxo") {
                        vm.openLastRecordedFlow()
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 11))
                    .foregroundStyle(Color.uishotAccent)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 18)
            .padding(.vertical, 12)
        }
        .onAppear {
            hexDraft = vm.pointerConfig.hexColor
        }
        .onChange(of: vm.pointerConfig.hexColor) { _, newVal in
            if PointerColorUtils.normalizeHex(hexDraft) != newVal {
                hexDraft = newVal
            }
        }
    }

    private func viewportButton(id: String, label: String, icon: String, action: @escaping () -> Void) -> some View {
        SidebarViewportPillButton(
            label: label,
            icon: icon,
            isSelected: vm.previewPresetId == id,
            action: action
        )
    }
}

private struct PurposePresetSectionView: View {
    @Bindable var vm: StudioViewModel
    var compact: Bool = false

    @State private var showSavePopover = false
    @State private var newNameDraft = ""
    @State private var newDescDraft = ""
    @State private var saveError: String?

    @State private var renamingPreset: PurposePreset? = nil
    @State private var renameDraft = ""
    @State private var renameError: String?

    var body: some View {
        let activeId = vm.activePurposePreset?.id

        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 4) {
                Text("Finalidade")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.secondary)
                InfoTooltipIcon(text: "Aplica em um clique dispositivos, temas, escala, página inteira, formato e perfil de vídeo.")
                Spacer()
                Button {
                    newNameDraft = ""
                    newDescDraft = ""
                    saveError = nil
                    showSavePopover = true
                } label: {
                    Image(systemName: "plus")
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .frame(width: 20, height: 20)
                        .background(Circle().fill(Color.primary.opacity(0.06)))
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .help("Salvar configuração atual como preset")
                .popover(isPresented: $showSavePopover, arrowEdge: .trailing) {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("Salvar preset de finalidade")
                            .font(.system(size: 12.5, weight: .semibold))

                        TextField("Nome (ex: Sprint review)", text: $newNameDraft)
                            .textFieldStyle(.roundedBorder)
                            .controlSize(.small)
                            .onSubmit { commitNewPreset() }

                        TextField("Descrição (opcional)", text: $newDescDraft)
                            .textFieldStyle(.roundedBorder)
                            .controlSize(.small)
                            .onSubmit { commitNewPreset() }

                        if let saveError {
                            Text(saveError)
                                .font(.system(size: 10.5))
                                .foregroundStyle(.red)
                        }

                        HStack {
                            Spacer()
                            Button("Cancelar") {
                                showSavePopover = false
                            }
                            .controlSize(.small)
                            Button("Salvar") {
                                commitNewPreset()
                            }
                            .buttonStyle(.borderedProminent)
                            .controlSize(.small)
                            .disabled(newNameDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        }
                    }
                    .padding(12)
                    .frame(width: 240)
                }
            }
            .padding(.horizontal, 8)

            VStack(spacing: 3) {
                ForEach(vm.purposePresets) { preset in
                    PurposePresetRow(
                        preset: preset,
                        isActive: activeId == preset.id,
                        compact: compact,
                        onApply: { vm.applyPurposePreset(preset) },
                        onRename: preset.isBuiltIn ? nil : {
                            renameDraft = preset.name
                            renameError = nil
                            renamingPreset = preset
                        },
                        onDelete: preset.isBuiltIn ? nil : {
                            do {
                                try vm.deleteCustomPurposePreset(id: preset.id)
                            } catch {
                                vm.errorMessage = error.localizedDescription
                            }
                        }
                    )
                }
            }
            .padding(.horizontal, 4)
        }
        .popover(
            isPresented: Binding(
                get: { renamingPreset != nil },
                set: { if !$0 { renamingPreset = nil } }
            ),
            arrowEdge: .trailing
        ) {
            VStack(alignment: .leading, spacing: 10) {
                Text("Renomear preset")
                    .font(.system(size: 12.5, weight: .semibold))

                TextField("Novo nome", text: $renameDraft)
                    .textFieldStyle(.roundedBorder)
                    .controlSize(.small)
                    .onSubmit { commitRename() }

                if let renameError {
                    Text(renameError)
                        .font(.system(size: 10.5))
                        .foregroundStyle(.red)
                }

                HStack {
                    Spacer()
                    Button("Cancelar") {
                        renamingPreset = nil
                    }
                    .controlSize(.small)
                    Button("Salvar") {
                        commitRename()
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                    .disabled(renameDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
            .padding(12)
            .frame(width: 220)
        }
    }

    private func commitNewPreset() {
        do {
            _ = try vm.saveCurrentConfigAsPurposePreset(
                name: newNameDraft,
                description: newDescDraft
            )
            showSavePopover = false
            saveError = nil
        } catch {
            saveError = error.localizedDescription
        }
    }

    private func commitRename() {
        guard let target = renamingPreset else { return }
        do {
            try vm.renameCustomPurposePreset(id: target.id, newName: renameDraft)
            renamingPreset = nil
            renameError = nil
        } catch {
            renameError = error.localizedDescription
        }
    }
}

private struct PurposePresetRow: View {
    let preset: PurposePreset
    let isActive: Bool
    let compact: Bool
    let onApply: () -> Void
    let onRename: (() -> Void)?
    let onDelete: (() -> Void)?

    @State private var isHovered = false

    var body: some View {
        HStack(spacing: 6) {
            Button(action: onApply) {
                HStack(spacing: 7) {
                    Image(systemName: preset.iconName)
                        .font(.system(size: compact ? 11 : 11.5, weight: .medium))
                        .foregroundStyle(isActive ? Color.white : Color.secondary)
                        .frame(width: 18)

                    VStack(alignment: .leading, spacing: 1) {
                        Text(preset.name)
                            .font(.system(size: compact ? 11.5 : 12, weight: isActive ? .semibold : .medium))
                            .foregroundStyle(isActive ? Color.white : Color.primary)
                            .lineLimit(1)

                        if !compact {
                            Text(preset.summaryText)
                                .font(.system(size: 10))
                                .foregroundStyle(isActive ? Color.white.opacity(0.82) : Color.secondary)
                                .lineLimit(1)
                        }
                    }

                    Spacer(minLength: 0)

                    if isActive {
                        Image(systemName: "checkmark")
                            .font(.system(size: 9.5, weight: .bold))
                            .foregroundStyle(.white)
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if let onRename, let onDelete {
                Menu {
                    Button("Renomear…", action: onRename)
                    Divider()
                    Button("Excluir", role: .destructive, action: onDelete)
                } label: {
                    Image(systemName: "ellipsis")
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(isActive ? Color.white.opacity(0.88) : Color.secondary)
                        .frame(width: 18, height: 18)
                        .contentShape(Rectangle())
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize()
                .opacity(isHovered || isActive ? 1.0 : 0.45)
                .help("Gerenciar preset")
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, compact ? 5 : 6)
        .background(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(
                    isActive
                        ? Color.uishotBrand
                        : Color.primary.opacity(isHovered ? 0.08 : 0.04)
                )
        )
        .overlay(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .strokeBorder(
                    isActive ? Color.white.opacity(0.22) : Color.primary.opacity(0.07),
                    lineWidth: 0.75
                )
        )
        .onHover { hovering in
            isHovered = hovering
        }
        .help("\(preset.description)\n\(preset.summaryText)")
        .contextMenu {
            Button("Aplicar", action: onApply)
            if let onRename, let onDelete {
                Divider()
                Button("Renomear…", action: onRename)
                Button("Excluir", role: .destructive, action: onDelete)
            }
        }
    }
}

private struct SidebarSurfaceModifier: ViewModifier {
    func body(content: Content) -> some View {
        if #available(macOS 26.0, *) {
            content
        } else {
            content
                .background(.ultraThinMaterial)
        }
    }
}

private struct SidebarIconCircleButton: View {
    let systemName: String
    let tooltip: String
    let action: () -> Void

    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(isHovered ? Color.primary : Color.secondary)
                .frame(width: 24, height: 24)
                .background(
                    Circle()
                        .fill(isHovered ? Color.primary.opacity(0.09) : Color.clear)
                )
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            isHovered = hovering
        }
        .help(tooltip)
    }
}

private struct SidebarPointerStyleButton: View {
    let style: PointerStyle
    let isSelected: Bool
    let action: () -> Void

    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            VStack(spacing: 3) {
                Image(systemName: style.iconName)
                    .font(.system(size: 12.5, weight: .medium))
                Text(style.shortLabel)
                    .font(.system(size: 10.5, weight: isSelected ? .semibold : .medium))
            }
            .foregroundStyle(isSelected ? .white : .primary)
            .frame(maxWidth: .infinity)
            .frame(height: 46)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(
                        isSelected
                            ? Color.uishotBrand
                            : Color.primary.opacity(isHovered ? 0.10 : 0.065)
                    )
            )
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(
                        isSelected ? Color.white.opacity(0.22) : Color.primary.opacity(0.09),
                        lineWidth: 0.75
                    )
            )
            .shadow(color: isSelected ? .black.opacity(0.16) : .clear, radius: 2.5, y: 1)
            .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            isHovered = hovering
        }
    }
}

private struct SidebarViewportPillButton: View {
    let label: String
    let icon: String
    let isSelected: Bool
    let action: () -> Void

    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Image(systemName: icon)
                    .font(.system(size: 11))
                Text(label)
                    .font(.system(size: 11.5, weight: isSelected ? .semibold : .medium))
            }
            .foregroundStyle(isSelected ? .white : .primary)
            .frame(maxWidth: .infinity)
            .frame(height: 32)
            .background(
                Capsule(style: .continuous)
                    .fill(
                        isSelected
                            ? Color.uishotBrand
                            : Color.primary.opacity(isHovered ? 0.10 : 0.065)
                    )
            )
            .overlay(
                Capsule(style: .continuous)
                    .strokeBorder(
                        isSelected ? Color.white.opacity(0.22) : Color.primary.opacity(0.09),
                        lineWidth: 0.75
                    )
            )
            .shadow(color: isSelected ? .black.opacity(0.16) : .clear, radius: 2.5, y: 1)
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            isHovered = hovering
        }
    }
}

struct SidebarSegmentedControl<Option: Identifiable & Hashable>: View {
    let options: [Option]
    @Binding var selection: Option
    let label: (Option) -> String
    var fontSize: CGFloat = 12
    var tooltip: (Option) -> String? = { _ in nil }
    @Namespace private var activeNamespace

    var body: some View {
        HStack(spacing: 2) {
            ForEach(options) { option in
                let isSelected = selection == option
                let button = Button {
                    withAnimation(.spring(response: 0.22, dampingFraction: 0.85)) {
                        selection = option
                    }
                } label: {
                    Text(label(option))
                        .font(.system(size: fontSize, weight: isSelected ? .semibold : .medium))
                        .lineLimit(1)
                        .minimumScaleFactor(0.82)
                        .padding(.horizontal, 3)
                        .foregroundStyle(isSelected ? .white : .primary)
                        .frame(maxWidth: .infinity)
                        .frame(height: 28)
                        .background {
                            if isSelected {
                                Capsule(style: .continuous)
                                    .fill(Color.uishotBrand)
                                    .overlay(
                                        Capsule(style: .continuous)
                                            .strokeBorder(Color.white.opacity(0.22), lineWidth: 0.75)
                                    )
                                    .shadow(color: .black.opacity(0.16), radius: 2, y: 1)
                                    .matchedGeometryEffect(id: "sidebarSegmentActive", in: activeNamespace)
                            }
                        }
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(isSelected ? [.isSelected] : [])

                if let tip = tooltip(option) {
                    button.help(tip)
                } else {
                    button
                }
            }
        }
        .padding(3)
        .frame(maxWidth: .infinity)
        .frame(height: 34)
        .background(
            Capsule(style: .continuous)
                .fill(Color.primary.opacity(0.07))
        )
        .overlay(
            Capsule(style: .continuous)
                .strokeBorder(Color.primary.opacity(0.09), lineWidth: 0.75)
        )
    }
}

struct InfoTooltipIcon: View {
    let text: String

    var body: some View {
        InfoTooltipAnchorView(text: text)
            .frame(width: 18, height: 18)
            .accessibilityLabel(text)
    }
}

private struct InfoTooltipAnchorView: NSViewRepresentable {
    let text: String

    func makeNSView(context: Context) -> InfoTooltipNSView {
        InfoTooltipNSView(text: text)
    }

    func updateNSView(_ nsView: InfoTooltipNSView, context: Context) {
        nsView.updateText(text)
    }

    static func dismantleNSView(_ nsView: InfoTooltipNSView, coordinator: ()) {
        nsView.hideTooltip()
    }
}

@MainActor
private final class InfoTooltipNSView: NSView {
    private var tooltipText: String
    private var trackingArea: NSTrackingArea?
    private var showWorkItem: DispatchWorkItem?
    private var tooltipPanel: NSPanel?
    private var tooltipLabel: NSTextField?
    private var isHovered = false
    private let iconView = NSImageView()

    init(text: String) {
        self.tooltipText = text
        super.init(frame: NSRect(x: 0, y: 0, width: 18, height: 18))
        wantsLayer = true

        let config = NSImage.SymbolConfiguration(pointSize: 11.5, weight: .regular)
        let image = NSImage(systemSymbolName: "info.circle", accessibilityDescription: text)?
            .withSymbolConfiguration(config)
        iconView.image = image
        iconView.imageScaling = .scaleProportionallyUpOrDown
        iconView.contentTintColor = NSColor.secondaryLabelColor.withAlphaComponent(0.8)
        iconView.translatesAutoresizingMaskIntoConstraints = false
        addSubview(iconView)

        NSLayoutConstraint.activate([
            iconView.centerXAnchor.constraint(equalTo: centerXAnchor),
            iconView.centerYAnchor.constraint(equalTo: centerYAnchor),
            iconView.widthAnchor.constraint(equalToConstant: 13),
            iconView.heightAnchor.constraint(equalToConstant: 13),
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func updateText(_ newText: String) {
        guard tooltipText != newText else { return }
        tooltipText = newText
        iconView.image?.accessibilityDescription = newText
        if let panel = tooltipPanel, panel.isVisible {
            showTooltip()
        }
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let trackingArea {
            removeTrackingArea(trackingArea)
        }
        let area = NSTrackingArea(
            rect: bounds,
            options: [.mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        trackingArea = area
    }

    override func mouseEntered(with event: NSEvent) {
        super.mouseEntered(with: event)
        isHovered = true
        iconView.contentTintColor = NSColor.labelColor
        scheduleShow()
    }

    override func mouseExited(with event: NSEvent) {
        super.mouseExited(with: event)
        isHovered = false
        iconView.contentTintColor = NSColor.secondaryLabelColor.withAlphaComponent(0.8)
        hideTooltip()
    }

    override func mouseDown(with event: NSEvent) {
        showWorkItem?.cancel()
        showWorkItem = nil
        showTooltip()
    }

    override func viewWillMove(toWindow newWindow: NSWindow?) {
        super.viewWillMove(toWindow: newWindow)
        if newWindow == nil {
            hideTooltip()
        }
    }

    private func scheduleShow() {
        showWorkItem?.cancel()
        let work = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated {
                guard let self, self.isHovered else { return }
                self.showTooltip()
            }
        }
        showWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15, execute: work)
    }

    private func showTooltip() {
        guard let hostWindow = window else { return }

        let maxTextWidth: CGFloat = 230
        let padX: CGFloat = 10
        let padY: CGFloat = 8

        let panel: NSPanel
        let label: NSTextField
        let visualView: NSVisualEffectView

        if let existingPanel = tooltipPanel,
           let existingLabel = tooltipLabel,
           let existingEffect = existingPanel.contentView as? NSVisualEffectView {
            panel = existingPanel
            label = existingLabel
            visualView = existingEffect
            label.stringValue = tooltipText
        } else {
            let newPanel = NSPanel(
                contentRect: .zero,
                styleMask: [.borderless, .nonactivatingPanel],
                backing: .buffered,
                defer: false
            )
            newPanel.isOpaque = false
            newPanel.backgroundColor = .clear
            newPanel.hasShadow = true
            newPanel.ignoresMouseEvents = true
            newPanel.level = .popUpMenu
            newPanel.hidesOnDeactivate = true
            newPanel.isReleasedWhenClosed = false

            let effect = NSVisualEffectView(frame: .zero)
            effect.material = .popover
            effect.state = .active
            effect.blendingMode = .behindWindow
            effect.wantsLayer = true
            effect.layer?.cornerRadius = 8
            effect.layer?.masksToBounds = true
            effect.layer?.borderWidth = 1
            effect.layer?.borderColor = NSColor.separatorColor.withAlphaComponent(0.6).cgColor

            let newLabel = NSTextField(wrappingLabelWithString: tooltipText)
            newLabel.font = .systemFont(ofSize: 11.5)
            newLabel.textColor = .labelColor
            newLabel.maximumNumberOfLines = 0
            newLabel.preferredMaxLayoutWidth = maxTextWidth
            newLabel.isEditable = false
            newLabel.isSelectable = false
            newLabel.drawsBackground = false
            newLabel.isBezeled = false

            effect.addSubview(newLabel)
            newPanel.contentView = effect

            tooltipPanel = newPanel
            tooltipLabel = newLabel
            panel = newPanel
            label = newLabel
            visualView = effect
        }

        let textSize = label.sizeThatFits(NSSize(width: maxTextWidth, height: .greatestFiniteMagnitude))
        let panelSize = NSSize(
            width: ceil(textSize.width) + padX * 2,
            height: ceil(textSize.height) + padY * 2
        )
        visualView.frame = NSRect(origin: .zero, size: panelSize)
        label.frame = NSRect(x: padX, y: padY, width: ceil(textSize.width), height: ceil(textSize.height))

        let rectInWindow = convert(bounds, to: nil)
        let rectOnScreen = hostWindow.convertToScreen(rectInWindow)
        let gap: CGFloat = 8
        var originX = rectOnScreen.maxX + gap
        var originY = rectOnScreen.midY - panelSize.height / 2

        if let screenFrame = (hostWindow.screen ?? NSScreen.main)?.visibleFrame {
            if originX + panelSize.width > screenFrame.maxX - 8 {
                originX = rectOnScreen.midX - panelSize.width / 2
                originY = rectOnScreen.maxY + gap
            }
            originX = max(screenFrame.minX + 8, min(originX, screenFrame.maxX - panelSize.width - 8))
            originY = max(screenFrame.minY + 8, min(originY, screenFrame.maxY - panelSize.height - 8))
        }

        panel.setFrame(NSRect(origin: NSPoint(x: originX, y: originY), size: panelSize), display: true)
        panel.orderFrontRegardless()
    }

    func hideTooltip() {
        showWorkItem?.cancel()
        showWorkItem = nil
        tooltipPanel?.orderOut(nil)
    }
}

private struct SidebarWebcamPreviewView: NSViewRepresentable {
    let image: CGImage
    let mirrorHorizontally: Bool

    func makeNSView(context: Context) -> SidebarWebcamPreviewNSView {
        SidebarWebcamPreviewNSView()
    }

    func updateNSView(_ nsView: SidebarWebcamPreviewNSView, context: Context) {
        nsView.image = image
        nsView.mirrorHorizontally = mirrorHorizontally
    }
}

private final class SidebarWebcamPreviewNSView: NSView {
    var image: CGImage? {
        didSet { needsDisplay = true }
    }
    var mirrorHorizontally: Bool = true {
        didSet { needsDisplay = true }
    }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        guard let ctx = NSGraphicsContext.current?.cgContext, let image else { return }

        let targetRect = bounds.insetBy(dx: 0.5, dy: 0.5)
        guard targetRect.width > 16, targetRect.height > 16 else { return }
        let clipPath = CGPath(roundedRect: targetRect, cornerWidth: 12, cornerHeight: 12, transform: nil)

        ctx.saveGState()
        ctx.addPath(clipPath)
        ctx.clip()
        ctx.interpolationQuality = .high

        if mirrorHorizontally {
            ctx.translateBy(x: targetRect.midX, y: targetRect.midY)
            ctx.scaleBy(x: -1, y: 1)
            ctx.translateBy(x: -targetRect.midX, y: -targetRect.midY)
        }

        let imgW = CGFloat(max(1, image.width))
        let imgH = CGFloat(max(1, image.height))
        let fillScale = max(targetRect.width / imgW, targetRect.height / imgH)
        let drawW = imgW * fillScale
        let drawH = imgH * fillScale
        let drawRect = CGRect(
            x: targetRect.midX - drawW / 2,
            y: targetRect.midY - drawH / 2,
            width: drawW,
            height: drawH
        )
        ctx.draw(image, in: drawRect)
        ctx.restoreGState()

        ctx.saveGState()
        ctx.addPath(clipPath)
        ctx.setStrokeColor(NSColor.separatorColor.withAlphaComponent(0.5).cgColor)
        ctx.setLineWidth(1)
        ctx.strokePath()
        ctx.restoreGState()
    }
}

private struct ScaleSegmentedControl: View {
    @Binding var selection: UInt8
    @Namespace private var activeNamespace

    private let options: [UInt8] = [1, 2, 3]

    var body: some View {
        HStack(spacing: 2) {
            ForEach(options, id: \.self) { value in
                let isSelected = selection == value
                Button {
                    withAnimation(.spring(response: 0.22, dampingFraction: 0.85)) {
                        selection = value
                    }
                } label: {
                    Text("\(value)x")
                        .font(.system(size: 12.5, weight: isSelected ? .semibold : .medium))
                        .foregroundStyle(isSelected ? .white : .primary)
                        .frame(maxWidth: .infinity)
                        .frame(height: 28)
                        .background {
                            if isSelected {
                                Capsule(style: .continuous)
                                    .fill(Color.uishotBrand)
                                    .overlay(
                                        Capsule(style: .continuous)
                                            .strokeBorder(Color.white.opacity(0.22), lineWidth: 0.75)
                                    )
                                    .shadow(color: .black.opacity(0.16), radius: 2, y: 1)
                                    .matchedGeometryEffect(id: "scaleActive", in: activeNamespace)
                            }
                        }
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(isSelected ? [.isSelected] : [])
                .help(scaleTooltip(for: value))
            }
        }
        .padding(3)
        .frame(maxWidth: .infinity)
        .frame(height: 34)
        .background(
            Capsule(style: .continuous)
                .fill(Color.primary.opacity(0.07))
        )
        .overlay(
            Capsule(style: .continuous)
                .strokeBorder(Color.primary.opacity(0.09), lineWidth: 0.75)
        )
    }

    private func scaleTooltip(for value: UInt8) -> String {
        switch value {
        case 1: return "1x usa resolução padrão (arquivos menores)."
        case 3: return "3x é ideal para telas Super Retina e impressão."
        default: return "2x é o padrão de telas Retina."
        }
    }
}

private struct SidebarCheckRow: View {
    let isChecked: Bool
    let icon: String
    let title: String
    let trailing: String?
    let action: () -> Void

    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 9) {
                ZStack {
                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                        .fill(isChecked ? Color.uishotBrand : Color.clear)
                        .frame(width: 15, height: 15)
                        .overlay(
                            RoundedRectangle(cornerRadius: 5, style: .continuous)
                                .strokeBorder(
                                    isChecked ? Color.white.opacity(0.22) : Color.secondary.opacity(0.45),
                                    lineWidth: 0.75
                                )
                        )

                    if isChecked {
                        Image(systemName: "checkmark")
                            .font(.system(size: 8.5, weight: .bold))
                            .foregroundStyle(.white)
                    }
                }

                Image(systemName: icon)
                    .font(.system(size: 13))
                    .foregroundStyle(Color.uishotAccent)
                    .frame(width: 16)

                Text(title)
                    .font(.system(size: 13))
                    .foregroundStyle(.primary)
                    .lineLimit(1)

                Spacer(minLength: 4)

                if let trailing {
                    Text(trailing)
                        .font(.system(size: 11))
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .background(
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(isHovered ? Color.primary.opacity(0.07) : Color.clear)
            )
            .contentShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            isHovered = hovering
        }
        .accessibilityAddTraits(isChecked ? [.isSelected] : [])
    }
}
