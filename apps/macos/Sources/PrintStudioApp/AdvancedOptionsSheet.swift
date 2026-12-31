import SwiftUI

struct AdvancedOptionsSheet: View {
    @Bindable var vm: StudioViewModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack {
                Text("Opções Avançadas")
                    .font(.system(size: 15, weight: .semibold))
                Spacer()
                Button("Concluído") {
                    dismiss()
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
                .keyboardShortcut(.defaultAction)
            }

            Form {
                Section("Captura") {
                    Picker("Modo", selection: $vm.captureMode) {
                        ForEach(CaptureMode.allCases) { mode in
                            Text(mode.rawValue).tag(mode)
                        }
                    }
                    .pickerStyle(.segmented)

                    Toggle("Página completa (full-page)", isOn: $vm.fullPage)

                    Picker("Formato", selection: $vm.format) {
                        Text("PNG").tag("png")
                        Text("WebP").tag("webp")
                    }
                    .pickerStyle(.segmented)

                    if vm.format == "png" {
                        Toggle("Otimizar PNG sem perdas (oxipng)", isOn: $vm.optimizePng)
                    }

                    LabeledContent("Concorrência CDP") {
                        HStack(spacing: 8) {
                            Slider(
                                value: Binding(
                                    get: { Double(vm.concurrency) },
                                    set: { vm.concurrency = Int($0.rounded()) }
                                ),
                                in: 1...6,
                                step: 1
                            )
                            .frame(width: 140)
                            Text("\(vm.concurrency)×")
                                .monospacedDigit()
                                .frame(width: 24, alignment: .trailing)
                        }
                    }
                }

                Section("Automação & Sessão") {
                    TextField("Seletor CSS para modal / drawer", text: $vm.openSelector, prompt: Text("button[aria-label=\"…\"]"))
                    TextField("Header Cookie", text: $vm.cookieHeader, prompt: Text("session=…; token=…"), axis: .vertical)
                        .lineLimit(2...4)
                }

                Section("Saída") {
                    LabeledContent("Pasta padrão ao salvar") {
                        HStack(spacing: 8) {
                            Text(vm.outputDisplayPath)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                                .truncationMode(.middle)
                            Button("Alterar…") {
                                vm.chooseOutputDirectory()
                            }
                            .controlSize(.small)
                        }
                    }

                    if let browser = vm.browserInfo {
                        LabeledContent("Navegador") {
                            Text(browser)
                                .foregroundStyle(.secondary)
                                .font(.system(size: 11.5))
                                .lineLimit(2)
                        }
                    }
                }
            }
            .formStyle(.grouped)
        }
        .padding(20)
        .frame(width: 460, height: 470)
    }
}
