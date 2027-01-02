import AppKit
import SwiftUI

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.appearance = StudioViewModel.shared.appAppearance.nsAppearance
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
            ApplicationsInstaller.promptMoveToApplicationsIfNeeded()
        }
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        let shouldClose = MainActor.assumeIsolated {
            StudioViewModel.shared.confirmCloseAndSaveIfNeeded(for: NSApp.keyWindow)
        }
        return shouldClose ? .terminateNow : .terminateCancel
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        MainActor.assumeIsolated {
            !StudioViewModel.shared.isDesktopFloatingHUDVisible && !StudioViewModel.shared.isRecordingFlow
        }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag {
            MainActor.assumeIsolated {
                StudioViewModel.shared.restoreMainWindowFromDockIfNeeded()
            }
        }
        return true
    }
}

@main
struct UishotApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @State private var vm = StudioViewModel.shared

    var body: some Scene {
        WindowGroup("uishot") {
            ContentView(vm: vm)
                .frame(minWidth: 960, minHeight: 620)
                .preferredColorScheme(vm.appAppearance.preferredColorScheme)
        }
        .windowToolbarStyle(.unified(showsTitle: false))
        .defaultSize(width: 1180, height: 740)
        .commands {
            // uishot → Sobre o uishot & Verificar Atualizações
            CommandGroup(replacing: .appInfo) {
                Button("Sobre o uishot") {
                    showAboutPanel()
                }
                Button("Verificar Atualizações…") {
                    vm.showAdvancedSheet = true
                    vm.checkForUpdates(manual: true)
                }
            }

            CommandGroup(replacing: .appSettings) {
                Button("Ajustes…") {
                    vm.showAdvancedSheet = true
                }
                .keyboardShortcut(",", modifiers: [.command])
            }

            // Arquivo
            CommandGroup(replacing: .newItem) {
                Button("Abrir Endereço…") {
                    vm.focusUrlTrigger += 1
                }
                .keyboardShortcut("l", modifiers: [.command])

                Button("Colar e Ir") {
                    vm.pasteAndGo()
                }
                .keyboardShortcut("v", modifiers: [.command, .shift])

                Divider()

                Button(vm.showLibraryOverlay ? "Fechar Biblioteca" : "Ver Biblioteca") {
                    if vm.showLibraryOverlay {
                        vm.showLibraryOverlay = false
                    } else {
                        vm.openLibraryOverview()
                    }
                }
                .keyboardShortcut("g", modifiers: [.command])

                Button("Salvar Todas em Pasta…") {
                    vm.saveAllToFolder()
                }
                .keyboardShortcut("s", modifiers: [.command])
                .disabled(vm.shots.isEmpty)

                Button("Exportar Todas como ZIP…") {
                    vm.exportAllZip()
                }
                .keyboardShortcut("s", modifiers: [.command, .shift])
                .disabled(vm.shots.isEmpty)

                Button("Mostrar Capturas da Sessão no Finder") {
                    vm.openOutputFolder()
                }
                .keyboardShortcut("o", modifiers: [.command, .shift])

                Button("Escolher Pasta de Saída…") {
                    vm.chooseOutputDirectory()
                }
                .keyboardShortcut("o", modifiers: [.command, .option])

                Divider()

                Button("Limpar Capturas da Sessão") {
                    vm.clearShots()
                }
                .keyboardShortcut(.delete, modifiers: [.command])
                .disabled(vm.shots.isEmpty)
            }

            // Captura
            CommandMenu("Captura") {
                Button("Capturar Agora") {
                    vm.startCapture()
                }
                .keyboardShortcut("r", modifiers: [.command])
                .disabled(vm.isBusy || !vm.canCapture)

                Button("Cancelar Captura") {
                    vm.cancelCapture()
                }
                .keyboardShortcut(".", modifiers: [.command])
                .disabled(!(vm.isBusy || vm.isCountdownActive))

                Menu("Temporizador") {
                    ForEach(CaptureTimerDelay.allCases) { delay in
                        Button {
                            vm.setCaptureTimerDelay(delay)
                        } label: {
                            if vm.captureTimerDelay == delay {
                                Label(delay.menuLabel, systemImage: "checkmark")
                            } else {
                                Text(delay.menuLabel)
                            }
                        }
                    }
                }

                Button("Captura de Menus em Lote…") {
                    vm.openRouteCrawlSheet()
                }
                .keyboardShortcut("m", modifiers: [.command, .shift])
                .disabled(vm.captureChannel == .desktop)

                Button(vm.isRecordingFlow ? "Parar Gravação de Fluxo" : "Gravar Fluxo (Prints + GIF)") {
                    if vm.isRecordingFlow {
                        vm.stopFlowRecording()
                    } else {
                        vm.startFlowRecording()
                    }
                }
                .keyboardShortcut("g", modifiers: [.command, .shift])
                .disabled(!vm.canRecord && !vm.isRecordingFlow)

                Button("Marcar Tela no Fluxo") {
                    vm.markManualFlowStep()
                }
                .keyboardShortcut("k", modifiers: [.command])
                .disabled(!vm.isRecordingFlow)

                Menu("Microfone do Fluxo") {
                    Button {
                        vm.selectMic(id: "")
                    } label: {
                        Label("Sem áudio", systemImage: vm.selectedMicId.isEmpty ? "checkmark" : "")
                    }

                    Button {
                        vm.selectMic(id: "default")
                    } label: {
                        Label("Microfone padrão", systemImage: vm.selectedMicId == "default" ? "checkmark" : "")
                    }

                    if !vm.audioInputDevices.isEmpty {
                        Divider()
                        ForEach(vm.audioInputDevices) { device in
                            Button {
                                vm.selectMic(id: device.id)
                            } label: {
                                Label(device.name, systemImage: vm.selectedMicId == device.id ? "checkmark" : "")
                            }
                        }
                    }

                    Divider()
                    Button("Atualizar microfones") {
                        vm.refreshAudioInputDevices()
                    }
                }

                Button {
                    vm.setSystemAudioEnabled(!vm.isSystemAudioEnabled)
                } label: {
                    Label(
                        "Gravar Áudio do Sistema (Desktop)",
                        systemImage: vm.isSystemAudioEnabled ? "checkmark" : ""
                    )
                }

                Menu("Câmera do Fluxo") {
                    Button {
                        vm.selectCamera(id: "")
                    } label: {
                        Label("Desligada", systemImage: vm.selectedCameraId.isEmpty ? "checkmark" : "")
                    }

                    Button {
                        vm.selectCamera(id: "default")
                    } label: {
                        Label("Câmera padrão", systemImage: vm.selectedCameraId == "default" ? "checkmark" : "")
                    }

                    if !vm.cameraInputDevices.isEmpty {
                        Divider()
                        ForEach(vm.cameraInputDevices) { device in
                            Button {
                                vm.selectCamera(id: device.id)
                            } label: {
                                Label(device.name, systemImage: vm.selectedCameraId == device.id ? "checkmark" : "")
                            }
                        }
                    }

                    Divider()
                    Button("Atualizar câmeras") {
                        vm.refreshCameraInputDevices()
                    }
                }

                Divider()

                Button {
                    vm.captureMode = .parallel
                } label: {
                    Label("Modo Paralelo", systemImage: vm.captureMode == .parallel ? "checkmark" : "")
                }
                .keyboardShortcut("1", modifiers: [.command, .option])

                Button {
                    vm.captureMode = .live
                } label: {
                    Label("Modo Ao Vivo (sem reload)", systemImage: vm.captureMode == .live ? "checkmark" : "")
                }
                .keyboardShortcut("2", modifiers: [.command, .option])

                Button {
                    vm.fullPage.toggle()
                } label: {
                    Label("Página Inteira (Vertical)", systemImage: vm.fullPage ? "checkmark" : "")
                }
                .keyboardShortcut("f", modifiers: [.command, .shift])

                Button {
                    vm.toggleRegionSelectionMode()
                } label: {
                    Label("Selecionar Área na Interface", systemImage: vm.isRegionSelectionMode ? "checkmark" : "")
                }
                .keyboardShortcut("a", modifiers: [.command, .shift])
                .disabled(!vm.canSelectRegion && !vm.isRegionSelectionMode)

                Divider()

                Menu("Presets por Finalidade") {
                    let activeId = vm.activePurposePreset?.id
                    ForEach(vm.purposePresets) { preset in
                        Button {
                            vm.applyPurposePreset(preset)
                        } label: {
                            Label(
                                preset.name,
                                systemImage: activeId == preset.id ? "checkmark" : ""
                            )
                        }
                    }
                }

                Divider()

                Menu("Escala (DPI)") {
                    Button {
                        vm.setScale(1)
                    } label: {
                        Label("1x (Padrão)", systemImage: vm.scale == 1 ? "checkmark" : "")
                    }
                    .keyboardShortcut("1", modifiers: [.control])

                    Button {
                        vm.setScale(2)
                    } label: {
                        Label("2x (Retina)", systemImage: vm.scale == 2 ? "checkmark" : "")
                    }
                    .keyboardShortcut("2", modifiers: [.control])

                    Button {
                        vm.setScale(3)
                    } label: {
                        Label("3x (Super Retina)", systemImage: vm.scale == 3 ? "checkmark" : "")
                    }
                    .keyboardShortcut("3", modifiers: [.control])
                }

                Menu("Temas") {
                    Button {
                        vm.toggleTheme("light")
                    } label: {
                        Label("Claro", systemImage: vm.selectedThemes.contains("light") ? "checkmark" : "")
                    }
                    .keyboardShortcut("l", modifiers: [.control])

                    Button {
                        vm.toggleTheme("dark")
                    } label: {
                        Label("Escuro", systemImage: vm.selectedThemes.contains("dark") ? "checkmark" : "")
                    }
                    .keyboardShortcut("d", modifiers: [.control])

                    Divider()

                    Button("Ambos os Temas") {
                        vm.setBothThemes()
                    }
                    .keyboardShortcut("b", modifiers: [.control])
                }

                Menu("Formato de Saída") {
                    Button {
                        vm.format = "png"
                    } label: {
                        Label("PNG", systemImage: vm.format == "png" ? "checkmark" : "")
                    }

                    Button {
                        vm.format = "webp"
                    } label: {
                        Label("WebP", systemImage: vm.format == "webp" ? "checkmark" : "")
                    }

                    Divider()

                    Button {
                        vm.optimizePng.toggle()
                    } label: {
                        Label("Otimizar PNG (oxipng)", systemImage: vm.optimizePng ? "checkmark" : "")
                    }
                    .disabled(vm.format != "png")
                }

                Menu("Concorrência CDP") {
                    ForEach(1...6, id: \.self) { level in
                        Button {
                            vm.concurrency = level
                        } label: {
                            Label("\(level)× workers", systemImage: vm.concurrency == level ? "checkmark" : "")
                        }
                    }
                }

                Divider()

                Button("Ajustes…") {
                    vm.showAdvancedSheet = true
                }
            }

            // Dispositivos
            CommandMenu("Dispositivos") {
                Button {
                    vm.toggleWindowDevice()
                } label: {
                    Label(
                        "Janela · \(Int(vm.windowViewportSize.width))×\(Int(vm.windowViewportSize.height))",
                        systemImage: vm.windowDeviceEnabled ? "checkmark" : ""
                    )
                }
                .keyboardShortcut("0", modifiers: [.command])

                Button {
                    vm.togglePreset("mobile-app")
                } label: {
                    Label("Mobile · 390", systemImage: vm.selectedPresetIds.contains("mobile-app") ? "checkmark" : "")
                }
                .keyboardShortcut("1", modifiers: [.command])

                Button {
                    vm.togglePreset("tablet-app")
                } label: {
                    Label("Tablet · 820", systemImage: vm.selectedPresetIds.contains("tablet-app") ? "checkmark" : "")
                }
                .keyboardShortcut("2", modifiers: [.command])

                Button {
                    vm.togglePreset("desktop-app")
                } label: {
                    Label("Desktop · 1440", systemImage: vm.selectedPresetIds.contains("desktop-app") ? "checkmark" : "")
                }
                .keyboardShortcut("3", modifiers: [.command])

                Button {
                    vm.toggleCustomDevice()
                } label: {
                    Label("Personalizado · \(vm.customWidth)×\(vm.customHeight)", systemImage: vm.customEnabled ? "checkmark" : "")
                }
                .keyboardShortcut("4", modifiers: [.command])

                Menu("Proporção Personalizada") {
                    ForEach(AspectRatioPreset.allCases) { ratio in
                        Button {
                            vm.selectCustomRatio(ratio)
                        } label: {
                            Label(ratio.rawValue, systemImage: vm.customRatio == ratio ? "checkmark" : "")
                        }
                    }
                }

                Divider()

                Button("Selecionar Todos os Principais") {
                    vm.selectPrimaryDevices()
                }

                Divider()

                Menu("Presets Extras (Web & Social)") {
                    ForEach(vm.extraPresets, id: \.id) { preset in
                        Button {
                            vm.toggleExtraPreset(preset.id)
                        } label: {
                            Label(
                                "\(preset.label) · \(preset.width)×\(preset.height)",
                                systemImage: vm.selectedPresetIds.contains(preset.id) ? "checkmark" : ""
                            )
                        }
                    }
                }
            }

            // Preview
            CommandMenu("Preview") {
                Button("Carregar Endereço no Preview") {
                    vm.loadUrlInPreview()
                }
                .keyboardShortcut(.return, modifiers: [.command])
                .disabled(vm.urlText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)

                Button("Recarregar") {
                    vm.reloadPreview()
                }
                .keyboardShortcut("r", modifiers: [.command, .shift])
                .disabled(vm.captureChannel == .desktop || !vm.isLiveActive)

                Button("Voltar") {
                    vm.goBack()
                }
                .keyboardShortcut("[", modifiers: [.command])
                .disabled(vm.captureChannel == .desktop || !vm.isLiveActive || !vm.canGoBack)

                Button("Avançar") {
                    vm.goForward()
                }
                .keyboardShortcut("]", modifiers: [.command])
                .disabled(vm.captureChannel == .desktop || !vm.isLiveActive || !vm.canGoForward)

                Divider()

                Menu("Viewport do Preview") {
                    Button {
                        vm.selectWindowPreview()
                    } label: {
                        Label(
                            "Tamanho da Janela (\(Int(vm.windowViewportSize.width))×\(Int(vm.windowViewportSize.height)))",
                            systemImage: vm.previewPresetId == "window" ? "checkmark" : ""
                        )
                    }
                    .keyboardShortcut("0", modifiers: [.command, .option])

                    Divider()

                    Button {
                        vm.selectPreviewPreset("desktop-app")
                    } label: {
                        Label("Desktop (1440×900)", systemImage: vm.previewPresetId == "desktop-app" ? "checkmark" : "")
                    }
                    .keyboardShortcut("d", modifiers: [.command, .option])

                    Button {
                        vm.selectPreviewPreset("tablet-app")
                    } label: {
                        Label("Tablet (820×1180)", systemImage: vm.previewPresetId == "tablet-app" ? "checkmark" : "")
                    }
                    .keyboardShortcut("t", modifiers: [.command, .option])

                    Button {
                        vm.selectPreviewPreset("mobile-app")
                    } label: {
                        Label("Mobile (390×844)", systemImage: vm.previewPresetId == "mobile-app" ? "checkmark" : "")
                    }
                    .keyboardShortcut("m", modifiers: [.command, .option])

                    Button {
                        vm.selectCustomPreview()
                    } label: {
                        Label("Personalizado (\(vm.customResolved.cssWidth)×\(vm.customResolved.cssHeight))", systemImage: vm.previewPresetId == "custom" ? "checkmark" : "")
                    }
                    .keyboardShortcut("p", modifiers: [.command, .option])
                }

                Menu("Tema do Preview") {
                    Button {
                        vm.setPreviewTheme("light")
                    } label: {
                        Label("Claro", systemImage: vm.previewTheme == "light" ? "checkmark" : "")
                    }

                    Button {
                        vm.setPreviewTheme("dark")
                    } label: {
                        Label("Escuro", systemImage: vm.previewTheme == "dark" ? "checkmark" : "")
                    }
                }

                Divider()

                Button("Encerrar Sessão do Preview") {
                    vm.closeLiveSession()
                }
                .disabled(!vm.isLiveActive)
            }

            // Visualizar
            CommandGroup(after: .sidebar) {
                Button(vm.showLibraryOverlay ? "Ocultar Biblioteca" : "Mostrar Biblioteca") {
                    if vm.showLibraryOverlay {
                        vm.showLibraryOverlay = false
                    } else {
                        vm.openLibraryOverview()
                    }
                }

                Button("Quick Look da Última Captura") {
                    vm.inspectLatestShot()
                }
                .keyboardShortcut("y", modifiers: [.command])
                .disabled(vm.shots.isEmpty)
            }
        }
    }

    @MainActor
    private func showAboutPanel() {
        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = .center
        paragraph.lineSpacing = 2

        let credits = NSMutableAttributedString(
            string: "Um capturador de prints de grande qualidade\n\n",
            attributes: [
                .font: NSFont.systemFont(ofSize: 12, weight: .medium),
                .foregroundColor: NSColor.labelColor,
                .paragraphStyle: paragraph,
            ]
        )

        credits.append(
            NSAttributedString(
                string: "Software livre sob licença ",
                attributes: [
                    .font: NSFont.systemFont(ofSize: 11),
                    .foregroundColor: NSColor.secondaryLabelColor,
                    .paragraphStyle: paragraph,
                ]
            )
        )

        credits.append(
            NSAttributedString(
                string: "GNU GPL v3.0",
                attributes: [
                    .font: NSFont.systemFont(ofSize: 11, weight: .medium),
                    .link: URL(string: "https://github.com/yanvancelis/uishot/blob/main/LICENSE")!,
                    .paragraphStyle: paragraph,
                ]
            )
        )

        credits.append(
            NSAttributedString(
                string: ", distribuído sem garantias.\n",
                attributes: [
                    .font: NSFont.systemFont(ofSize: 11),
                    .foregroundColor: NSColor.secondaryLabelColor,
                    .paragraphStyle: paragraph,
                ]
            )
        )

        credits.append(
            NSAttributedString(
                string: "github.com/yanvancelis/uishot",
                attributes: [
                    .font: NSFont.systemFont(ofSize: 11),
                    .link: URL(string: "https://github.com/yanvancelis/uishot")!,
                    .paragraphStyle: paragraph,
                ]
            )
        )

        NSApp.orderFrontStandardAboutPanel(options: [
            .applicationName: "uishot",
            .credits: credits,
            NSApplication.AboutPanelOptionKey(rawValue: "Copyright"):
                "Copyright © 2026 Yan Vancelis. Licença GNU GPL v3.0.",
        ])
    }
}
