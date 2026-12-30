import PrintStudioFFI
import SwiftUI

struct PresetSidebarView: View {
    @Bindable var vm: StudioViewModel
    @State private var advancedOpen = false

    private let groups: [(key: String, label: String)] = [
        ("app", "App"),
        ("web", "Web"),
        ("social", "Social"),
    ]

    var body: some View {
        List {
            ForEach(groups, id: \.key) { group in
                let items = vm.presets(in: group.key)
                let allOn = items.allSatisfy { vm.selectedPresetIds.contains($0.id) }

                Section {
                    ForEach(items, id: \.id) { preset in
                        let isSelected = vm.selectedPresetIds.contains(preset.id)
                        Button {
                            vm.togglePreset(preset.id)
                        } label: {
                            HStack(spacing: 8) {
                                Image(systemName: isSelected ? "checkmark.square.fill" : "square")
                                    .foregroundStyle(isSelected ? Color.accentColor : Color.secondary)
                                    .font(.system(size: 13))
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(preset.label)
                                        .font(.system(size: 12, weight: .medium))
                                        .foregroundStyle(.primary)
                                    Text(
                                        "\(preset.width)×\(preset.height) → \(Int(preset.width) * Int(vm.scale))×\(Int(preset.height) * Int(vm.scale))"
                                    )
                                    .font(.system(size: 10.5))
                                    .monospacedDigit()
                                    .foregroundStyle(.secondary)
                                }
                                Spacer(minLength: 0)
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .padding(.vertical, 2)
                    }
                } header: {
                    HStack {
                        Text(group.label)
                        Spacer()
                        Button(allOn ? "Limpar" : "Todos") {
                            vm.toggleGroup(group.key)
                        }
                        .buttonStyle(.link)
                        .font(.system(size: 11))
                    }
                }
            }

            Section {
                DisclosureGroup("Avançado", isExpanded: $advancedOpen) {
                    VStack(alignment: .leading, spacing: 10) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Abrir modal / drawer (CSS)")
                                .font(.system(size: 11, weight: .medium))
                                .foregroundStyle(.secondary)
                            TextField("button[aria-label=\"…\"]", text: $vm.openSelector)
                                .textFieldStyle(.roundedBorder)
                                .font(.system(size: 11.5))
                        }

                        VStack(alignment: .leading, spacing: 4) {
                            Text("Cookies")
                                .font(.system(size: 11, weight: .medium))
                                .foregroundStyle(.secondary)
                            TextField("session=…; token=…", text: $vm.cookieHeader, axis: .vertical)
                                .textFieldStyle(.roundedBorder)
                                .lineLimit(2...4)
                                .font(.system(size: 11.5))
                        }

                        Picker("Formato", selection: $vm.format) {
                            Text("PNG").tag("png")
                            Text("WebP").tag("webp")
                        }
                        .pickerStyle(.segmented)

                        if vm.format == "png" {
                            Toggle("Otimizar PNG (oxipng)", isOn: $vm.optimizePng)
                                .font(.system(size: 11.5))
                        }

                        VStack(alignment: .leading, spacing: 3) {
                            HStack {
                                Text("Concorrência CDP")
                                    .font(.system(size: 11, weight: .medium))
                                    .foregroundStyle(.secondary)
                                Spacer()
                                Text("\(vm.concurrency)×")
                                    .font(.system(size: 11))
                                    .monospacedDigit()
                            }
                            Slider(
                                value: Binding(
                                    get: { Double(vm.concurrency) },
                                    set: { vm.concurrency = Int($0.rounded()) }
                                ),
                                in: 1...6,
                                step: 1
                            )
                        }
                    }
                    .padding(.vertical, 6)
                }
            }

            if let browser = vm.browserInfo {
                Section {
                    Label(browser, systemImage: "globe")
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }
            }
        }
        .listStyle(.sidebar)
    }
}
