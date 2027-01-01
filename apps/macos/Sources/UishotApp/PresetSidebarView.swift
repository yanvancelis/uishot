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
            } else {
                captureSidebarContent
            }
        }
        .background(.ultraThinMaterial)
    }

    private var captureSidebarContent: some View {
        VStack(alignment: .leading, spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    // Escala
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(spacing: 5) {
                            Text("Escala")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(.secondary)
                            Image(systemName: "info.circle")
                                .font(.system(size: 11))
                                .foregroundStyle(.secondary.opacity(0.75))
                                .help("1x usa resolução padrão (arquivos menores).\n2x é o padrão de telas Retina.\n3x é ideal para telas Super Retina e impressão.")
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
                                RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    .fill(Color.primary.opacity(0.04))
                            )
                            .padding(.horizontal, 6)
                            .padding(.top, 2)
                        }
                    }

                    // Área de captura
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 5) {
                            Text("Área")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(.secondary)
                            Image(systemName: "info.circle")
                                .font(.system(size: 11))
                                .foregroundStyle(.secondary.opacity(0.75))
                                .help("Por padrão captura apenas a tela visível. Ative Página inteira para capturar toda a altura vertical.")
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

                if vm.shots.isEmpty {
                    Text("Mantidas na sessão até fechar")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                } else {
                    Button {
                        withAnimation(.spring(response: 0.25, dampingFraction: 0.85)) {
                            vm.showCapturesOverlay = true
                        }
                    } label: {
                        Text("\(vm.shots.count) na sessão · Ver capturas")
                            .font(.system(size: 11))
                            .foregroundStyle(Color.uishotAccent)
                            .lineLimit(1)
                    }
                    .buttonStyle(.plain)
                    .help("Ver capturas da sessão (⌘G)")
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

private struct RecordingSidebarContent: View {
    @Bindable var vm: StudioViewModel
    @State private var hexDraft: String = "#FF6543"

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    // Qualidade da gravação (mesmo padrão visual da Escala)
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(spacing: 5) {
                            Text("Qualidade")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(.secondary)
                            Image(systemName: "info.circle")
                                .font(.system(size: 11))
                                .foregroundStyle(.secondary.opacity(0.75))
                                .help("Web: 1x a 15 fps (mais leve para sites).\nAlta: 2x Retina a 20 fps (nitidez ideal).\nUltra: 2x Retina a 30 fps (definição máxima).")
                        }
                        .padding(.horizontal, 8)

                        RecordingQualityControl(
                            selection: Binding(
                                get: { vm.recordingQuality },
                                set: { vm.setRecordingQuality($0) }
                            )
                        )
                        .disabled(vm.isRecordingFlow)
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

                                Button {
                                    vm.refreshCameraInputDevices()
                                } label: {
                                    Image(systemName: "arrow.clockwise")
                                        .font(.system(size: 10.5))
                                        .foregroundStyle(.secondary)
                                }
                                .buttonStyle(.plain)
                                .help("Atualizar câmeras")
                            }
                            .padding(.horizontal, 8)

                            ZStack {
                                RoundedRectangle(cornerRadius: 10, style: .continuous)
                                    .fill(Color.primary.opacity(0.06))

                                if let camImage = vm.liveWebcamImage {
                                    SidebarWebcamPreviewView(
                                        image: camImage,
                                        config: vm.webcamConfig,
                                        borderHex: vm.pointerConfig.hexColor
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

                            VStack(alignment: .leading, spacing: 8) {
                                if vm.webcamConfig.shape == .cutout {
                                    HStack(spacing: 4) {
                                        let isLeft = (vm.webcamConfig.corner == .bottomLeft || vm.webcamConfig.corner == .topLeft)
                                        Button {
                                            vm.webcamConfig.corner = .bottomLeft
                                        } label: {
                                            Text("Esquerda")
                                                .font(.system(size: 11.5, weight: isLeft ? .semibold : .medium))
                                                .foregroundStyle(isLeft ? .white : .primary)
                                                .frame(maxWidth: .infinity)
                                                .frame(height: 24)
                                                .background(
                                                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                                                        .fill(isLeft ? Color.uishotBrand : Color.primary.opacity(0.06))
                                                )
                                        }
                                        .buttonStyle(.plain)

                                        Button {
                                            vm.webcamConfig.corner = .bottomRight
                                        } label: {
                                            Text("Direita")
                                                .font(.system(size: 11.5, weight: !isLeft ? .semibold : .medium))
                                                .foregroundStyle(!isLeft ? .white : .primary)
                                                .frame(maxWidth: .infinity)
                                                .frame(height: 24)
                                                .background(
                                                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                                                        .fill(!isLeft ? Color.uishotBrand : Color.primary.opacity(0.06))
                                                )
                                        }
                                        .buttonStyle(.plain)
                                    }
                                } else {
                                    HStack(spacing: 4) {
                                        ForEach(WebcamCorner.allCases) { corner in
                                            let isSelected = vm.webcamConfig.corner == corner
                                            Button {
                                                vm.webcamConfig.corner = corner
                                            } label: {
                                                Text(corner.symbol)
                                                    .font(.system(size: 12, weight: .semibold))
                                                    .foregroundStyle(isSelected ? .white : .primary)
                                                    .frame(maxWidth: .infinity)
                                                    .frame(height: 24)
                                                    .background(
                                                        RoundedRectangle(cornerRadius: 5, style: .continuous)
                                                            .fill(isSelected ? Color.uishotBrand : Color.primary.opacity(0.06))
                                                    )
                                            }
                                            .buttonStyle(.plain)
                                            .help(corner.label)
                                        }
                                    }
                                }

                                Picker("", selection: $vm.webcamConfig.shape) {
                                    ForEach(WebcamShape.allCases) { shape in
                                        Text(shape.label).tag(shape)
                                    }
                                }
                                .labelsHidden()
                                .pickerStyle(.segmented)
                                .controlSize(.small)

                                Picker("", selection: $vm.webcamConfig.size) {
                                    ForEach(WebcamSize.allCases) { size in
                                        Text(size.label).tag(size)
                                    }
                                }
                                .labelsHidden()
                                .pickerStyle(.segmented)
                                .controlSize(.small)

                                if vm.webcamConfig.shape != .cutout {
                                    Toggle("Borda na cor da marca", isOn: $vm.webcamConfig.showColoredBorder)
                                        .toggleStyle(.switch)
                                        .controlSize(.mini)
                                        .font(.system(size: 11.5))
                                }
                            }
                            .padding(.horizontal, 8)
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

                                Button {
                                    vm.refreshAudioInputDevices()
                                } label: {
                                    Image(systemName: "arrow.clockwise")
                                        .font(.system(size: 10.5))
                                        .foregroundStyle(.secondary)
                                }
                                .buttonStyle(.plain)
                                .help("Atualizar microfones")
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
                                let isSelected = vm.pointerConfig.style == style
                                Button {
                                    vm.pointerConfig.style = style
                                } label: {
                                    VStack(spacing: 3) {
                                        Image(systemName: style.iconName)
                                            .font(.system(size: 12.5, weight: .medium))
                                        Text(style.shortLabel)
                                            .font(.system(size: 10.5, weight: isSelected ? .semibold : .medium))
                                    }
                                    .foregroundStyle(isSelected ? .white : .primary)
                                    .frame(maxWidth: .infinity)
                                    .frame(height: 44)
                                    .background(
                                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                                            .fill(isSelected ? Color.uishotBrand : Color.primary.opacity(0.06))
                                    )
                                }
                                .buttonStyle(.plain)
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
                                    if vm.isLiveActive {
                                        Button {
                                            vm.refreshPagePrimaryColors()
                                        } label: {
                                            Image(systemName: "eyedropper")
                                                .font(.system(size: 10))
                                                .foregroundStyle(.secondary)
                                        }
                                        .buttonStyle(.plain)
                                        .help("Recapturar cores da página")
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
                                        .font(.system(size: 11, design: .monospaced))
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
                            Picker("", selection: $vm.pointerConfig.size) {
                                ForEach(PointerSize.allCases) { size in
                                    Text(size.label).tag(size)
                                }
                            }
                            .labelsHidden()
                            .pickerStyle(.segmented)
                            .controlSize(.small)
                            .padding(.horizontal, 8)

                            Toggle("Onda no clique", isOn: $vm.pointerConfig.showClickRipple)
                                .toggleStyle(.switch)
                                .controlSize(.mini)
                                .font(.system(size: 11.5))
                                .padding(.horizontal, 8)
                        }
                    }

                    // Enquadramento rápido do preview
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
                } else {
                    Text(vm.isLiveActive ? "Pronto para gravar · ⌘⇧G" : "Abra um site para gravar")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }

                if vm.lastRecordedFlow != nil && !vm.isRecordingFlow {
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
        let isSelected = vm.previewPresetId == id
        return Button(action: action) {
            HStack(spacing: 5) {
                Image(systemName: icon)
                    .font(.system(size: 11))
                Text(label)
                    .font(.system(size: 11, weight: isSelected ? .semibold : .medium))
            }
            .foregroundStyle(isSelected ? .white : .primary)
            .frame(maxWidth: .infinity)
            .frame(height: 28)
            .background(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(isSelected ? Color.uishotBrand : Color.primary.opacity(0.06))
            )
        }
        .buttonStyle(.plain)
    }
}

private struct RecordingQualityControl: View {
    @Binding var selection: RecordingQuality
    @Namespace private var qualityNamespace

    var body: some View {
        HStack(spacing: 2) {
            ForEach(RecordingQuality.allCases) { quality in
                let isSelected = selection == quality
                Button {
                    withAnimation(.spring(response: 0.22, dampingFraction: 0.85)) {
                        selection = quality
                    }
                } label: {
                    Text(quality.label)
                        .font(.system(size: 12, weight: isSelected ? .semibold : .medium))
                        .foregroundStyle(isSelected ? .white : .primary)
                        .frame(maxWidth: .infinity)
                        .frame(height: 26)
                        .background {
                            if isSelected {
                                RoundedRectangle(cornerRadius: 6, style: .continuous)
                                    .fill(Color.uishotBrand)
                                    .shadow(color: .black.opacity(0.18), radius: 2, y: 1)
                                    .matchedGeometryEffect(id: "recordingQualityActive", in: qualityNamespace)
                            }
                        }
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(isSelected ? [.isSelected] : [])
                .help(quality.tooltip)
            }
        }
        .padding(2.5)
        .frame(maxWidth: .infinity)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(Color.primary.opacity(0.08))
        )
    }
}

private struct SidebarWebcamPreviewView: NSViewRepresentable {
    let image: CGImage
    let config: WebcamConfig
    let borderHex: String

    func makeNSView(context: Context) -> SidebarWebcamPreviewNSView {
        SidebarWebcamPreviewNSView()
    }

    func updateNSView(_ nsView: SidebarWebcamPreviewNSView, context: Context) {
        nsView.image = image
        nsView.config = config
        nsView.borderHex = borderHex
    }
}

private final class SidebarWebcamPreviewNSView: NSView {
    var image: CGImage? {
        didSet { needsDisplay = true }
    }
    var config = WebcamConfig() {
        didSet { needsDisplay = true }
    }
    var borderHex: String = "#FF6543" {
        didSet { needsDisplay = true }
    }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        guard let ctx = NSGraphicsContext.current?.cgContext, let image else { return }

        if config.shape == .cutout {
            let bgPath = CGPath(roundedRect: bounds, cornerWidth: 10, cornerHeight: 10, transform: nil)
            ctx.saveGState()
            ctx.addPath(bgPath)
            ctx.clip()

            // Grade sutil (checkerboard) para evidenciar transparência no preview
            let tile: CGFloat = 10
            let darkColor = NSColor.labelColor.withAlphaComponent(0.065).cgColor
            let lightColor = NSColor.labelColor.withAlphaComponent(0.02).cgColor
            let cols = Int(ceil(bounds.width / tile))
            let rows = Int(ceil(bounds.height / tile))
            for row in 0..<rows {
                for col in 0..<cols {
                    let isDark = (row + col) % 2 == 0
                    ctx.setFillColor(isDark ? darkColor : lightColor)
                    ctx.fill(CGRect(x: CGFloat(col) * tile, y: CGFloat(row) * tile, width: tile, height: tile))
                }
            }

            let drawSide = min(bounds.width - 8, bounds.height - 4)
            guard drawSide > 20 else {
                ctx.restoreGState()
                return
            }
            let drawRect = CGRect(
                x: bounds.midX - drawSide / 2,
                y: 0,
                width: drawSide,
                height: drawSide
            )
            ctx.interpolationQuality = .high
            ctx.setShadow(
                offset: CGSize(width: 0, height: 2),
                blur: 8,
                color: CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 0.24)
            )
            if config.mirrorHorizontally {
                ctx.translateBy(x: drawRect.midX, y: drawRect.midY)
                ctx.scaleBy(x: -1, y: 1)
                ctx.translateBy(x: -drawRect.midX, y: -drawRect.midY)
            }
            ctx.draw(image, in: drawRect)
            ctx.restoreGState()
            return
        }

        let size = min(bounds.width, bounds.height) - 16
        guard size > 20 else { return }
        let circleRect = CGRect(
            x: bounds.midX - size / 2,
            y: bounds.midY - size / 2,
            width: size,
            height: size
        )
        let cornerRadius: CGFloat = config.shape == .circle ? (size / 2.0) : (size * 0.22)
        let clipPath = CGPath(roundedRect: circleRect, cornerWidth: cornerRadius, cornerHeight: cornerRadius, transform: nil)

        ctx.saveGState()
        ctx.addPath(clipPath)
        ctx.clip()
        ctx.interpolationQuality = .high
        if config.mirrorHorizontally {
            ctx.translateBy(x: circleRect.midX, y: circleRect.midY)
            ctx.scaleBy(x: -1, y: 1)
            ctx.translateBy(x: -circleRect.midX, y: -circleRect.midY)
        }
        ctx.draw(image, in: circleRect)
        ctx.restoreGState()

        ctx.saveGState()
        ctx.addPath(clipPath)
        let borderColor = config.showColoredBorder
            ? PointerColorUtils.cgColor(from: borderHex, alpha: 0.96)
            : CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 0.85)
        ctx.setStrokeColor(borderColor)
        ctx.setLineWidth(2.5)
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
                                RoundedRectangle(cornerRadius: 6, style: .continuous)
                                    .fill(Color.uishotBrand)
                                    .shadow(color: .black.opacity(0.18), radius: 2, y: 1)
                                    .matchedGeometryEffect(id: "scaleActive", in: activeNamespace)
                            }
                        }
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(isSelected ? [.isSelected] : [])
                .help(scaleTooltip(for: value))
            }
        }
        .padding(2.5)
        .frame(maxWidth: .infinity)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(Color.primary.opacity(0.08))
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
                    RoundedRectangle(cornerRadius: 4, style: .continuous)
                        .fill(isChecked ? Color.uishotBrand : Color.clear)
                        .frame(width: 14, height: 14)
                        .overlay(
                            RoundedRectangle(cornerRadius: 4, style: .continuous)
                                .strokeBorder(
                                    isChecked ? Color.clear : Color.secondary.opacity(0.45),
                                    lineWidth: 1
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
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(isHovered ? Color.primary.opacity(0.06) : Color.clear)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            isHovered = hovering
        }
        .accessibilityAddTraits(isChecked ? [.isSelected] : [])
    }
}
