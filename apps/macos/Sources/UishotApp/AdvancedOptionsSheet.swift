import UishotFFI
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

                    LabeledContent("Navegador") {
                        VStack(alignment: .trailing, spacing: 6) {
                            HStack(spacing: 6) {
                                Picker(
                                    "",
                                    selection: Binding(
                                        get: { vm.selectedBrowserPath },
                                        set: { vm.selectBrowser(path: $0.isEmpty ? nil : $0) }
                                    )
                                ) {
                                    Text(vm.hasManagedBrowser ? "Automático (Chromium integrado)" : "Automático").tag("")
                                    ForEach(vm.availableBrowsers, id: \.path) { browser in
                                        Text(browserDisplayName(browser)).tag(browser.path)
                                    }
                                }
                                .labelsHidden()
                                .frame(maxWidth: 230)

                                Button {
                                    vm.refreshBrowsers()
                                } label: {
                                    Image(systemName: "arrow.clockwise")
                                }
                                .buttonStyle(.borderless)
                                .help("Atualizar lista de navegadores")
                            }

                            if vm.isDownloadingBrowser {
                                VStack(alignment: .leading, spacing: 4) {
                                    if vm.browserDownloadFraction > 0 {
                                        ProgressView(value: vm.browserDownloadFraction)
                                            .frame(width: 230)
                                    } else {
                                        ProgressView()
                                            .controlSize(.small)
                                    }
                                    HStack {
                                        Text(vm.browserDownloadPhase)
                                            .font(.system(size: 10.5))
                                            .foregroundStyle(.secondary)
                                            .lineLimit(1)
                                        Spacer()
                                        if !vm.browserDownloadDetail.isEmpty {
                                            Text(vm.browserDownloadDetail)
                                                .font(.system(size: 10.5).monospacedDigit())
                                                .foregroundStyle(.secondary)
                                        }
                                    }
                                    .frame(width: 230)
                                }
                            } else {
                                Button(vm.hasManagedBrowser ? "Atualizar Chromium integrado…" : "Baixar Chromium integrado…") {
                                    vm.installManagedBrowser()
                                }
                                .controlSize(.small)
                            }
                        }
                    }
                }
            }
            .formStyle(.grouped)
        }
        .padding(20)
        .frame(width: 480, height: 520)
    }

    private func browserDisplayName(_ browser: FfiBrowserInfo) -> String {
        if let ver = browser.version, !ver.isEmpty {
            let shortVer = ver.split(separator: " ").last.map(String.init) ?? ver
            return "\(browser.name) (\(shortVer))"
        }
        return browser.name
    }
}
