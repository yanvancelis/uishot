import QuickAccessKit
import SwiftUI
import UishotFFI

private enum SettingsTab: String, CaseIterable, Identifiable {
    case general = "Geral"
    case capture = "Captura"
    case files = "Arquivos"
    case advanced = "Avançado"

    var id: String { rawValue }

    var symbol: String {
        switch self {
        case .general: return "gearshape"
        case .capture: return "camera.viewfinder"
        case .files: return "folder"
        case .advanced: return "gearshape.2"
        }
    }
}

private struct SettingsSnapshot {
    let appAppearance: AppAppearance
    let transcriptLocale: TranscriptLocale
    let autoCheckUpdates: Bool
    let captureMode: CaptureMode
    let fullPage: Bool
    let format: String
    let optimizePng: Bool
    let scale: UInt8
    let desktopHideSystemCursorInRecording: Bool
    let desktopIncludeWindowShadow: Bool
    let desktopOpaqueWindowBackground: Bool
    let concurrency: Int
    let openSelector: String
    let cookieHeader: String
    let quickAccessSettings: QuickAccessSettings
}

struct AdvancedOptionsSheet: View {
    @Bindable var vm: StudioViewModel
    @Bindable private var quickAccess = QuickAccessModel.shared
    @Environment(\.dismiss) private var dismiss

    @State private var selectedTab: SettingsTab = .general
    @State private var initialSnapshot: SettingsSnapshot?
    @State private var showHelpPopover: Bool = false

    private static let quickAccessTimeoutOptions: [Double] = [3, 6, 10, 15, 30, 0]
    private static let labelColumnWidth: CGFloat = 172

    var body: some View {
        VStack(spacing: 0) {
            settingsHeader

            Divider()

            ScrollView(.vertical, showsIndicators: true) {
                VStack(alignment: .leading, spacing: 0) {
                    switch selectedTab {
                    case .general:
                        generalTabContent
                    case .capture:
                        captureTabContent
                    case .files:
                        filesTabContent
                    case .advanced:
                        advancedTabContent
                    }
                }
                .padding(.horizontal, 28)
                .padding(.vertical, 20)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            Divider()

            settingsFooter
        }
        .frame(width: 620, height: 520)
        .background(Color(nsColor: .windowBackgroundColor))
        .tint(.uishotBrand)
        .onAppear {
            initialSnapshot = SettingsSnapshot(
                appAppearance: vm.appAppearance,
                transcriptLocale: vm.transcriptLocale,
                autoCheckUpdates: vm.autoCheckUpdates,
                captureMode: vm.captureMode,
                fullPage: vm.fullPage,
                format: vm.format,
                optimizePng: vm.optimizePng,
                scale: vm.scale,
                desktopHideSystemCursorInRecording: vm.desktopHideSystemCursorInRecording,
                desktopIncludeWindowShadow: vm.desktopIncludeWindowShadow,
                desktopOpaqueWindowBackground: vm.desktopOpaqueWindowBackground,
                concurrency: vm.concurrency,
                openSelector: vm.openSelector,
                cookieHeader: vm.cookieHeader,
                quickAccessSettings: quickAccess.settings
            )
        }
    }

    // MARK: - Cabeçalho estilo Ajustes do macOS

    private var settingsHeader: some View {
        VStack(spacing: 10) {
            Text(selectedTab.rawValue)
                .font(.system(size: 13.5, weight: .semibold))
                .foregroundStyle(.primary)

            HStack(spacing: 6) {
                ForEach(SettingsTab.allCases) { tab in
                    let isSelected = selectedTab == tab
                    Button {
                        selectedTab = tab
                    } label: {
                        VStack(spacing: 4) {
                            Image(systemName: tab.symbol)
                                .font(.system(size: 19, weight: isSelected ? .medium : .regular))
                                .foregroundStyle(isSelected ? Color.uishotAccent : Color.secondary)
                                .frame(height: 24)
                            Text(tab.rawValue)
                                .font(.system(size: 11, weight: isSelected ? .semibold : .regular))
                                .foregroundStyle(isSelected ? Color.uishotAccent : Color.secondary)
                        }
                        .frame(width: 74, height: 52)
                        .background(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .fill(isSelected ? Color.primary.opacity(0.08) : Color.clear)
                        )
                        .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .padding(.top, 12)
        .padding(.bottom, 10)
        .frame(maxWidth: .infinity)
    }

    // MARK: - Aba: Geral

    private var generalTabContent: some View {
        VStack(alignment: .leading, spacing: 0) {
            settingsRow("Aparência:") {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 12) {
                        ForEach(AppAppearance.allCases) { option in
                            AppearanceOptionCard(
                                appearance: option,
                                isSelected: vm.appAppearance == option
                            ) {
                                vm.setAppAppearance(option)
                            }
                        }
                    }

                    settingsCaption("Escolha entre seguir a aparência do macOS ou fixar o tema claro ou escuro em todo o app.")
                }
            }

            sectionDivider

            settingsRow("Transcrição:") {
                VStack(alignment: .leading, spacing: 6) {
                    Picker("", selection: $vm.transcriptLocale) {
                        ForEach(TranscriptLocale.allCases) { locale in
                            Text(locale.label).tag(locale)
                        }
                    }
                    .labelsHidden()
                    .frame(width: 220, alignment: .leading)

                    settingsCaption("Idioma usado pelo Apple Speech local ao transcrever a narração dos seus fluxos em legendas.")
                }
            }

            sectionDivider

            settingsRow("Atualizações:") {
                VStack(alignment: .leading, spacing: 8) {
                    Toggle(
                        "Verificar atualizações automaticamente",
                        isOn: Binding(
                            get: { vm.autoCheckUpdates },
                            set: { vm.setAutoCheckUpdates($0) }
                        )
                    )
                    .toggleStyle(.checkbox)

                    HStack(spacing: 10) {
                        Text("Versão atual: v\(vm.currentAppVersion)")
                            .font(.system(size: 11.5).monospacedDigit())
                            .foregroundStyle(.secondary)

                        updateStatusView
                    }

                    settingsCaption("Quando houver uma nova versão no GitHub, um aviso aparece direto na barra superior para baixar, verificar e reiniciar.")
                }
            }
        }
    }

    @ViewBuilder
    private var updateStatusView: some View {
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
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
            }

        case .upToDate:
            HStack(spacing: 8) {
                Text("Você está na versão mais recente")
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                Button("Verificar novamente") {
                    vm.checkForUpdates(manual: true)
                }
                .controlSize(.small)
            }

        case .available(let info):
            HStack(spacing: 8) {
                Text("v\(info.version) disponível")
                    .font(.system(size: 11.5, weight: .semibold).monospacedDigit())
                    .foregroundStyle(.green)
                Button("Atualizar e reiniciar") {
                    vm.installAvailableUpdate()
                }
                .buttonStyle(.borderedProminent)
                .tint(.green)
                .controlSize(.small)
            }

        case .downloading(let progress, let detail):
            HStack(spacing: 8) {
                if progress > 0 {
                    ProgressView(value: progress)
                        .frame(width: 120)
                } else {
                    ProgressView()
                        .controlSize(.small)
                }
                Text(detail.isEmpty ? "Baixando…" : "Baixando… \(detail)")
                    .font(.system(size: 11).monospacedDigit())
                    .foregroundStyle(.secondary)
            }

        case .installing:
            HStack(spacing: 6) {
                ProgressView()
                    .controlSize(.small)
                Text("Instalando e reiniciando…")
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
            }

        case .failed(let msg):
            HStack(spacing: 8) {
                Text(msg)
                    .font(.system(size: 11))
                    .foregroundStyle(.red)
                    .lineLimit(1)
                Button("Tentar novamente") {
                    vm.checkForUpdates(manual: true)
                }
                .controlSize(.small)
            }
        }
    }

    // MARK: - Aba: Captura

    private var captureTabContent: some View {
        VStack(alignment: .leading, spacing: 0) {
            settingsRow("Modo:") {
                VStack(alignment: .leading, spacing: 6) {
                    Picker("", selection: $vm.captureMode) {
                        ForEach(CaptureMode.allCases) { mode in
                            Text(mode.rawValue).tag(mode)
                        }
                    }
                    .labelsHidden()
                    .frame(width: 220, alignment: .leading)

                    settingsCaption("O modo paralelo renderiza vários dispositivos ao mesmo tempo. O modo ao vivo captura o estado exato da tela sem recarregar.")
                }
            }

            sectionDivider

            settingsRow("Página:") {
                VStack(alignment: .leading, spacing: 8) {
                    VStack(alignment: .leading, spacing: 4) {
                        Toggle("Capturar página completa (vertical)", isOn: $vm.fullPage)
                            .toggleStyle(.checkbox)
                        settingsCaption("Quando desativado, apenas a área visível do dispositivo é capturada.")
                    }

                    VStack(alignment: .leading, spacing: 4) {
                        Toggle("Otimizar PNG sem perdas (oxipng)", isOn: $vm.optimizePng)
                            .toggleStyle(.checkbox)
                            .disabled(vm.format != "png")
                        settingsCaption("Reduz o tamanho do arquivo mantendo a qualidade pixel a pixel. Disponível apenas para PNG.")
                    }
                }
            }

            sectionDivider

            settingsRow("Formato:") {
                Picker("", selection: $vm.format) {
                    Text("PNG").tag("png")
                    Text("WebP").tag("webp")
                }
                .labelsHidden()
                .frame(width: 140, alignment: .leading)
            }

            settingsRow("Escala:") {
                Picker(
                    "",
                    selection: Binding(
                        get: { vm.scale },
                        set: { vm.setScale($0) }
                    )
                ) {
                    Text("1x (Padrão)").tag(UInt8(1))
                    Text("2x (Retina)").tag(UInt8(2))
                    Text("3x (Ultra)").tag(UInt8(3))
                }
                .labelsHidden()
                .frame(width: 140, alignment: .leading)
            }
            .padding(.top, 10)

            sectionDivider

            settingsRow("Miniatura:") {
                VStack(alignment: .leading, spacing: 8) {
                    Toggle("Mostrar miniatura flutuante após capturar", isOn: $quickAccess.settings.isEnabled)
                        .toggleStyle(.checkbox)

                    HStack(spacing: 12) {
                        HStack(spacing: 6) {
                            Text("Canto:")
                                .font(.system(size: 12))
                                .foregroundStyle(.secondary)
                            Picker("", selection: $quickAccess.settings.corner) {
                                ForEach(QuickAccessCorner.allCases) { corner in
                                    Text(corner.label).tag(corner)
                                }
                            }
                            .labelsHidden()
                            .frame(width: 148)
                            .disabled(!quickAccess.settings.isEnabled)
                        }

                        HStack(spacing: 6) {
                            Text("Fechar:")
                                .font(.system(size: 12))
                                .foregroundStyle(.secondary)
                            Picker("", selection: $quickAccess.settings.timeout) {
                                ForEach(Self.quickAccessTimeoutOptions, id: \.self) { seconds in
                                    Text(seconds == 0 ? "Nunca" : "Após \(Int(seconds)) s").tag(seconds)
                                }
                            }
                            .labelsHidden()
                            .frame(width: 112)
                            .disabled(!quickAccess.settings.isEnabled)
                        }
                    }

                    settingsCaption("Aparece sobre as outras janelas ao tirar um print pela barra flutuante. Arraste para o Figma, Slack, Notion, Mail ou Finder. A contagem pausa com o mouse em cima.")
                }
            }

            sectionDivider

            settingsRow("Tela e Janela:") {
                VStack(alignment: .leading, spacing: 6) {
                    Toggle(
                        "Gravar áudio do sistema ao gravar desktop",
                        isOn: Binding(
                            get: { vm.isSystemAudioEnabled },
                            set: { vm.setSystemAudioEnabled($0) }
                        )
                    )
                    .toggleStyle(.checkbox)
                    Toggle("Ocultar cursor do sistema ao gravar desktop", isOn: $vm.desktopHideSystemCursorInRecording)
                        .toggleStyle(.checkbox)
                    Toggle("Incluir sombra nas capturas de janela", isOn: $vm.desktopIncludeWindowShadow)
                        .toggleStyle(.checkbox)
                    Toggle("Fundo opaco em capturas de janela", isOn: $vm.desktopOpaqueWindowBackground)
                        .toggleStyle(.checkbox)
                }
            }
        }
    }

    // MARK: - Aba: Arquivos

    private var filesTabContent: some View {
        VStack(alignment: .leading, spacing: 0) {
            settingsRow("Projetos:") {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 8) {
                        Text(vm.projectsLibraryDisplayPath)
                            .font(.system(size: 12.5))
                            .foregroundStyle(.primary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(
                                RoundedRectangle(cornerRadius: 6, style: .continuous)
                                    .fill(Color.primary.opacity(0.05))
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 6, style: .continuous)
                                    .strokeBorder(Color.primary.opacity(0.10), lineWidth: 0.75)
                            )

                        Button("Abrir") {
                            vm.openProjectsLibraryInFinder()
                        }
                        .controlSize(.small)

                        Button("Alterar…") {
                            vm.chooseProjectsLibraryDirectory(confirmOnboarding: false)
                        }
                        .controlSize(.small)
                    }

                    settingsCaption("Pasta onde sessões, prints, vídeos, áudios e legendas ficam salvos automaticamente.")
                }
            }

            sectionDivider

            settingsRow("Exportação:") {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 8) {
                        Text(vm.outputDisplayPath)
                            .font(.system(size: 12.5))
                            .foregroundStyle(.primary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(
                                RoundedRectangle(cornerRadius: 6, style: .continuous)
                                    .fill(Color.primary.opacity(0.05))
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 6, style: .continuous)
                                    .strokeBorder(Color.primary.opacity(0.10), lineWidth: 0.75)
                            )

                        Button("Alterar…") {
                            vm.chooseOutputDirectory()
                        }
                        .controlSize(.small)
                    }

                    settingsCaption("Pasta padrão sugerida quando você salva arquivos ou pacotes fora da biblioteca de sessões.")
                }
            }

            sectionDivider

            settingsRow("Navegador:") {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 8) {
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
                        .frame(maxWidth: 290)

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
                                    .frame(width: 290)
                            } else {
                                ProgressView()
                                    .controlSize(.small)
                            }
                            HStack {
                                Text(vm.browserDownloadPhase)
                                    .font(.system(size: 11))
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                                Spacer()
                                if !vm.browserDownloadDetail.isEmpty {
                                    Text(vm.browserDownloadDetail)
                                        .font(.system(size: 11).monospacedDigit())
                                        .foregroundStyle(.secondary)
                                }
                            }
                            .frame(width: 290)
                        }
                    } else {
                        Button(vm.hasManagedBrowser ? "Atualizar Chromium integrado…" : "Baixar Chromium integrado…") {
                            vm.installManagedBrowser()
                        }
                        .controlSize(.small)
                    }

                    settingsCaption("No modo Automático, o uishot usa o próprio Chromium integrado sem depender nem pedir acesso a outros navegadores instalados.")
                }
            }
        }
    }

    // MARK: - Aba: Avançado

    private var advancedTabContent: some View {
        VStack(alignment: .leading, spacing: 0) {
            settingsRow("Concorrência:") {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 10) {
                        Slider(
                            value: Binding(
                                get: { Double(vm.concurrency) },
                                set: { vm.concurrency = Int($0.rounded()) }
                            ),
                            in: 1...6,
                            step: 1
                        )
                        .frame(width: 220)

                        Text("\(vm.concurrency)× \(vm.concurrency == 1 ? "worker" : "workers")")
                            .font(.system(size: 12, weight: .medium).monospacedDigit())
                            .foregroundStyle(.secondary)
                            .frame(minWidth: 68, alignment: .leading)
                    }

                    settingsCaption("Quantidade de páginas capturadas em paralelo durante uma rodada. Valores menores consomem menos memória.")
                }
            }

            sectionDivider

            settingsRow("Seletor CSS:") {
                VStack(alignment: .leading, spacing: 6) {
                    TextField("button[aria-label=\"…\"]", text: $vm.openSelector)
                        .textFieldStyle(.roundedBorder)
                        .frame(maxWidth: 340)

                    settingsCaption("Opcional. Clica automaticamente no elemento correspondente antes de capturar para abrir modais, menus ou drawers.")
                }
            }

            sectionDivider

            settingsRow("Header Cookie:") {
                VStack(alignment: .leading, spacing: 6) {
                    TextField("session=…; token=…", text: $vm.cookieHeader, axis: .vertical)
                        .textFieldStyle(.roundedBorder)
                        .lineLimit(3...5)
                        .frame(maxWidth: 340)

                    settingsCaption("Opcional. Envia cookies de sessão junto com as requisições ao capturar páginas que exigem autenticação.")
                }
            }
        }
    }

    // MARK: - Rodapé

    private var settingsFooter: some View {
        HStack {
            Button {
                showHelpPopover.toggle()
            } label: {
                Image(systemName: "questionmark")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.primary.opacity(0.85))
                    .frame(width: 24, height: 24)
                    .background(Circle().fill(Color.primary.opacity(0.08)))
                    .overlay(Circle().strokeBorder(Color.primary.opacity(0.12), lineWidth: 0.75))
            }
            .buttonStyle(.plain)
            .help("Ajuda e atalhos")
            .popover(isPresented: $showHelpPopover, arrowEdge: .top) {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Ajuda dos Ajustes")
                        .font(.system(size: 12.5, weight: .semibold))
                    Text("Use ⌘, para abrir os Ajustes a qualquer momento. As alterações de tema são aplicadas na hora e podem ser revertidas clicando em Cancelar.")
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(14)
                .frame(width: 270)
            }

            Spacer()

            HStack(spacing: 10) {
                Button("Cancelar") {
                    restoreSnapshot()
                    dismiss()
                }
                .keyboardShortcut(.cancelAction)
                .controlSize(.regular)

                Button("OK") {
                    dismiss()
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
                .controlSize(.regular)
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
    }

    // MARK: - Helpers de layout

    private func settingsRow<Content: View>(_ label: String, @ViewBuilder content: () -> Content) -> some View {
        HStack(alignment: .top, spacing: 14) {
            Text(label)
                .font(.system(size: 12.5))
                .foregroundStyle(.primary)
                .frame(width: Self.labelColumnWidth, alignment: .trailing)
                .padding(.top, 2)

            content()
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func settingsCaption(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 11.5))
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }

    private var sectionDivider: some View {
        Divider()
            .padding(.vertical, 16)
    }

    private func restoreSnapshot() {
        guard let snap = initialSnapshot else { return }
        vm.setAppAppearance(snap.appAppearance)
        vm.transcriptLocale = snap.transcriptLocale
        vm.setAutoCheckUpdates(snap.autoCheckUpdates)
        vm.captureMode = snap.captureMode
        vm.fullPage = snap.fullPage
        vm.format = snap.format
        vm.optimizePng = snap.optimizePng
        vm.setScale(snap.scale)
        vm.desktopHideSystemCursorInRecording = snap.desktopHideSystemCursorInRecording
        vm.desktopIncludeWindowShadow = snap.desktopIncludeWindowShadow
        vm.desktopOpaqueWindowBackground = snap.desktopOpaqueWindowBackground
        vm.concurrency = snap.concurrency
        vm.openSelector = snap.openSelector
        vm.cookieHeader = snap.cookieHeader
        quickAccess.settings = snap.quickAccessSettings
    }

    private func browserDisplayName(_ browser: FfiBrowserInfo) -> String {
        if let ver = browser.version, !ver.isEmpty {
            let shortVer = ver.split(separator: " ").last.map(String.init) ?? ver
            return "\(browser.name) (\(shortVer))"
        }
        return browser.name
    }
}

private struct AppearanceOptionCard: View {
    let appearance: AppAppearance
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 6) {
                ZStack {
                    switch appearance {
                    case .light:
                        miniWindow(isDark: false)
                    case .dark:
                        miniWindow(isDark: true)
                    case .system:
                        HStack(spacing: 0) {
                            miniWindowHalf(isDark: false)
                            miniWindowHalf(isDark: true)
                        }
                    }
                }
                .frame(width: 78, height: 50)
                .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .strokeBorder(
                            isSelected ? Color.uishotBrand : Color.primary.opacity(0.18),
                            lineWidth: isSelected ? 2 : 0.75
                        )
                )
                .shadow(color: .black.opacity(0.10), radius: 2, y: 1)

                Text(appearance.label)
                    .font(.system(size: 11.5, weight: isSelected ? .semibold : .regular))
                    .foregroundStyle(isSelected ? Color.uishotAccent : Color.primary)
            }
        }
        .buttonStyle(.plain)
    }

    private func miniWindow(isDark: Bool) -> some View {
        let bg = isDark ? Color(red: 0.14, green: 0.15, blue: 0.17) : Color(red: 0.96, green: 0.96, blue: 0.98)
        let sidebar = isDark ? Color(red: 0.20, green: 0.21, blue: 0.24) : Color(red: 0.89, green: 0.90, blue: 0.93)
        let bar = isDark ? Color.white.opacity(0.18) : Color.black.opacity(0.12)
        return VStack(spacing: 0) {
            HStack(spacing: 3) {
                Circle().fill(Color.red.opacity(0.85)).frame(width: 4, height: 4)
                Circle().fill(Color.yellow.opacity(0.85)).frame(width: 4, height: 4)
                Circle().fill(Color.green.opacity(0.85)).frame(width: 4, height: 4)
                Spacer()
            }
            .padding(.horizontal, 5)
            .frame(height: 11)
            .background(sidebar)

            HStack(spacing: 0) {
                VStack(spacing: 3) {
                    RoundedRectangle(cornerRadius: 1.5).fill(Color.uishotBrand).frame(width: 14, height: 3.5)
                    RoundedRectangle(cornerRadius: 1.5).fill(bar).frame(width: 14, height: 3)
                    RoundedRectangle(cornerRadius: 1.5).fill(bar).frame(width: 14, height: 3)
                    Spacer()
                }
                .padding(.top, 5)
                .frame(width: 22)
                .background(sidebar.opacity(0.75))

                VStack(spacing: 4) {
                    RoundedRectangle(cornerRadius: 3).fill(bar).frame(height: 18)
                    HStack(spacing: 4) {
                        RoundedRectangle(cornerRadius: 2).fill(Color.uishotBrand.opacity(0.65)).frame(height: 6)
                        RoundedRectangle(cornerRadius: 2).fill(bar).frame(height: 6)
                    }
                    Spacer()
                }
                .padding(5)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(bg)
            }
        }
    }

    private func miniWindowHalf(isDark: Bool) -> some View {
        let bg = isDark ? Color(red: 0.14, green: 0.15, blue: 0.17) : Color(red: 0.96, green: 0.96, blue: 0.98)
        let sidebar = isDark ? Color(red: 0.20, green: 0.21, blue: 0.24) : Color(red: 0.89, green: 0.90, blue: 0.93)
        let bar = isDark ? Color.white.opacity(0.18) : Color.black.opacity(0.12)
        return VStack(spacing: 0) {
            Rectangle().fill(sidebar).frame(height: 11)
            VStack(spacing: 4) {
                RoundedRectangle(cornerRadius: 2).fill(bar).frame(height: 14)
                RoundedRectangle(cornerRadius: 2).fill(Color.uishotBrand.opacity(0.75)).frame(height: 6)
                Spacer()
            }
            .padding(5)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(bg)
        }
        .frame(width: 39, height: 50)
    }
}
