import PrintStudioFFI
import SwiftUI

struct PresetSidebarView: View {
    @Bindable var vm: StudioViewModel
    @State private var widthDraft: String = ""
    @State private var heightDraft: String = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    // Escala
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Escala")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 8)

                        ScaleSegmentedControl(
                            selection: Binding(
                                get: { vm.scale },
                                set: { vm.setScale($0) }
                            )
                        )
                        .padding(.horizontal, 8)

                        Text(vm.scaleHint)
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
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
                        Text("Área")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(.secondary)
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

                        Text("Por padrão captura apenas a tela visível.")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 8)
                            .padding(.top, 2)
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
                                .foregroundStyle(Color.accentColor)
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
                            .foregroundStyle(Color.accentColor)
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
        .background(.ultraThinMaterial)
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
                                    .fill(Color.accentColor)
                                    .shadow(color: .black.opacity(0.18), radius: 2, y: 1)
                                    .matchedGeometryEffect(id: "scaleActive", in: activeNamespace)
                            }
                        }
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(isSelected ? [.isSelected] : [])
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
                        .fill(isChecked ? Color.accentColor : Color.clear)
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
                    .foregroundStyle(Color.accentColor)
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
