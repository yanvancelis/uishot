import PrintStudioFFI
import SwiftUI

struct PresetSidebarView: View {
    @Bindable var vm: StudioViewModel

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

                        Picker("Escala", selection: $vm.scale) {
                            Text("1x").tag(UInt8(1))
                            Text("2x").tag(UInt8(2))
                            Text("3x").tag(UInt8(3))
                        }
                        .labelsHidden()
                        .pickerStyle(.segmented)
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

                Button {
                    vm.openOutputFolder()
                } label: {
                    Text("Salvas em \(vm.outputDisplayPath)")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                .buttonStyle(.plain)
                .help("Abrir pasta no Finder (⌘⇧O)")
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 18)
            .padding(.vertical, 12)
        }
        .background(.ultraThinMaterial)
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
