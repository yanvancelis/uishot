import QuickAccessKit
import UishotFFI
import SwiftUI

struct AdvancedOptionsSheet: View {
    @Bindable var vm: StudioViewModel
    @Bindable private var quickAccess = QuickAccessModel.shared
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

                Section {
                    Toggle("Mostrar miniatura flutuante após capturar", isOn: $quickAccess.settings.isEnabled)

                    Picker("Canto da tela", selection: $quickAccess.settings.corner) {
                        ForEach(QuickAccessCorner.allCases) { corner in
                            Text(corner.label).tag(corner)
                        }
                    }
                    .disabled(!quickAccess.settings.isEnabled)

                    Picker("Fechar automaticamente", selection: $quickAccess.settings.timeout) {
                        ForEach(Self.quickAccessTimeoutOptions, id: \.self) { seconds in
                            Text(seconds == 0 ? "Nunca" : "Após \(Int(seconds)) s").tag(seconds)
                        }
                    }
                    .disabled(!quickAccess.settings.isEnabled)
                } header: {
                    Text("Miniatura pós-captura")
                } footer: {
                    Text("Aparece sobre as outras janelas quando você tira um print de tela pela barra flutuante de captura. Arraste para o Figma, Slack, Notion, Mail ou Finder. A contagem pausa com o mouse em cima.")
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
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

                    LabeledContent("Pasta de projetos (auto-save)") {
                        HStack(spacing: 8) {
                            Text(vm.projectsLibraryDisplayPath)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                                .truncationMode(.middle)
                            Button("Abrir") {
                                vm.openProjectsLibraryInFinder()
                            }
                            .controlSize(.small)
                            Button("Alterar…") {
                                vm.chooseProjectsLibraryDirectory(confirmOnboarding: false)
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

                Section("Atualizações") {
                    LabeledContent("Versão atual") {
                        Text("v\(vm.currentAppVersion)")
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                    }

                    Toggle(
                        "Verificar atualizações automaticamente",
                        isOn: Binding(
                            get: { vm.autoCheckUpdates },
                            set: { vm.setAutoCheckUpdates($0) }
                        )
                    )

                    LabeledContent("Status") {
                        switch vm.updateState {
                        case .idle:
                            Button("Verificar agora") {
                                vm.checkForUpdates(manual: true)
                            }
                            .controlSize(.small)

                        case .checking:
                            HStack(spacing: 6) {
                                ProgressView()
                                    .controlSize(.small)
                                Text("Verificando…")
                                    .foregroundStyle(.secondary)
                                    .font(.system(size: 11.5))
                            }

                        case .upToDate:
                            HStack(spacing: 8) {
                                Text("Você está na versão mais recente")
                                    .foregroundStyle(.secondary)
                                    .font(.system(size: 11.5))
                                Button("Verificar novamente") {
                                    vm.checkForUpdates(manual: true)
                                }
                                .controlSize(.small)
                            }

                        case .available(let info):
                            HStack(spacing: 8) {
                                Text("v\(info.version) disponível")
                                    .foregroundStyle(.green)
                                    .font(.system(size: 11.5, weight: .semibold))
                                Button("Atualizar e reiniciar") {
                                    vm.installAvailableUpdate()
                                }
                                .buttonStyle(.borderedProminent)
                                .tint(.green)
                                .controlSize(.small)
                            }

                        case .downloading(let progress, let detail):
                            VStack(alignment: .trailing, spacing: 4) {
                                if progress > 0 {
                                    ProgressView(value: progress)
                                        .frame(width: 210)
                                } else {
                                    ProgressView()
                                        .controlSize(.small)
                                }
                                Text(detail.isEmpty ? "Baixando atualização…" : "Baixando… \(detail)")
                                    .font(.system(size: 10.5).monospacedDigit())
                                    .foregroundStyle(.secondary)
                            }

                        case .installing:
                            HStack(spacing: 6) {
                                ProgressView()
                                    .controlSize(.small)
                                Text("Instalando e reiniciando…")
                                    .foregroundStyle(.secondary)
                                    .font(.system(size: 11.5))
                            }

                        case .failed(let msg):
                            VStack(alignment: .trailing, spacing: 4) {
                                Text(msg)
                                    .foregroundStyle(.red)
                                    .font(.system(size: 10.5))
                                    .lineLimit(2)
                                    .multilineTextAlignment(.trailing)
                                Button("Tentar novamente") {
                                    vm.checkForUpdates(manual: true)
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
        .frame(width: 480, height: 730)
        .tint(.uishotBrand)
    }

    private static let quickAccessTimeoutOptions: [Double] = [3, 6, 10, 15, 30, 0]

    private func browserDisplayName(_ browser: FfiBrowserInfo) -> String {
        if let ver = browser.version, !ver.isEmpty {
            let shortVer = ver.split(separator: " ").last.map(String.init) ?? ver
            return "\(browser.name) (\(shortVer))"
        }
        return browser.name
    }
}
