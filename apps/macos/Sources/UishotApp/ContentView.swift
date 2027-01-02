import AppKit
import QuickLook
import SwiftUI

private enum FullWindowContext: Equatable {
    case none
    case flowEditor
    case mediaPreview
}

private struct FullWindowContextOverlay<Content: View>: View {
    @ViewBuilder let content: () -> Content

    var body: some View {
        content()
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .ignoresSafeArea()
            .transition(.move(edge: .bottom))
    }
}

struct ContentView: View {
    @Bindable var vm: StudioViewModel
    @State private var flowEditorHeader = FlowEditorHeaderState()
    @State private var mediaPreviewHeader = MediaPreviewHeaderState()

    private var activeFullWindowContext: FullWindowContext {
        if vm.showFlowReviewSheet { return .flowEditor }
        if vm.expandedLibraryPreview != nil { return .mediaPreview }
        return .none
    }

    private var isFullWindowContextActive: Bool {
        activeFullWindowContext != .none
    }

    private var isContentBlocked: Bool {
        vm.showLibraryOverlay || vm.showDesktopPickerOverlay || isFullWindowContextActive
    }

    var body: some View {
        ZStack {
            NavigationSplitView {
                PresetSidebarView(vm: vm)
                    .navigationSplitViewColumnWidth(min: 220, ideal: 236, max: 270)
            } detail: {
                ZStack {
                    VStack(spacing: 0) {
                        if let err = vm.errorMessage {
                            HStack(spacing: 8) {
                                Image(systemName: "exclamationmark.triangle.fill")
                                    .foregroundStyle(.red)
                                Text(err)
                                    .font(.system(size: 11.5))
                                    .lineLimit(2)
                                Spacer()
                                Button("Fechar") { vm.errorMessage = nil }
                                    .controlSize(.mini)
                            }
                            .padding(.horizontal, 16)
                            .padding(.vertical, 6)
                            .background(Color.red.opacity(0.1))
                        }

                        LivePreviewView(vm: vm)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }

                    // Pilha flutuante de capturas (canto inferior direito)
                    if vm.isBusy || (vm.showFloatingCaptureStack && !vm.shots.isEmpty) {
                        FloatingCaptureStackView(vm: vm)
                            .padding(.trailing, 22)
                            .padding(.bottom, 22)
                            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
                            .transition(.scale(scale: 0.88).combined(with: .opacity))
                    }
                }
                .animation(.spring(response: 0.3, dampingFraction: 0.8), value: vm.isBusy || (vm.showFloatingCaptureStack && !vm.shots.isEmpty))
            }
            .scaleEffect(isFullWindowContextActive ? 0.985 : 1.0)
            .opacity(isFullWindowContextActive ? 0.45 : 1.0)
            .allowsHitTesting(!isContentBlocked)
            .navigationTitle("")
            .toolbar(removing: isFullWindowContextActive ? .sidebarToggle : nil)
            .toolbar {
                if activeFullWindowContext == .flowEditor {
                    if #available(macOS 26.0, *) {
                        ToolbarItem(id: "flow.leading", placement: .navigation) {
                            FlowEditorLeadingToolbarView(header: flowEditorHeader)
                                .padding(.leading, 8)
                        }
                        .sharedBackgroundVisibility(.hidden)
                    } else {
                        ToolbarItem(id: "flow.leading", placement: .navigation) {
                            FlowEditorLeadingToolbarView(header: flowEditorHeader)
                                .padding(.leading, 8)
                        }
                    }

                    if #available(macOS 26.0, *) {
                        ToolbarItem(id: "flow.center", placement: .principal) {
                            FlowEditorCenterToolbarView(header: flowEditorHeader)
                        }
                        .sharedBackgroundVisibility(.hidden)
                    } else {
                        ToolbarItem(id: "flow.center", placement: .principal) {
                            FlowEditorCenterToolbarView(header: flowEditorHeader)
                        }
                    }

                    if #available(macOS 26.0, *) {
                        ToolbarItem(id: "flow.trailing", placement: .primaryAction) {
                            FlowEditorTrailingToolbarView(header: flowEditorHeader)
                                .padding(.trailing, 8)
                        }
                        .sharedBackgroundVisibility(.hidden)
                    } else {
                        ToolbarItem(id: "flow.trailing", placement: .primaryAction) {
                            FlowEditorTrailingToolbarView(header: flowEditorHeader)
                                .padding(.trailing, 8)
                        }
                    }
                } else if activeFullWindowContext == .mediaPreview {
                    if #available(macOS 26.0, *) {
                        ToolbarItem(id: "preview.leading", placement: .navigation) {
                            MediaPreviewLeadingToolbarView(header: mediaPreviewHeader)
                                .padding(.leading, 8)
                        }
                        .sharedBackgroundVisibility(.hidden)
                    } else {
                        ToolbarItem(id: "preview.leading", placement: .navigation) {
                            MediaPreviewLeadingToolbarView(header: mediaPreviewHeader)
                                .padding(.leading, 8)
                        }
                    }

                    if #available(macOS 26.0, *) {
                        ToolbarItem(id: "preview.spacer", placement: .principal) {
                            Color.clear
                                .frame(minWidth: 20, maxWidth: .infinity, maxHeight: 1)
                        }
                        .sharedBackgroundVisibility(.hidden)
                    } else {
                        ToolbarItem(id: "preview.spacer", placement: .principal) {
                            Color.clear
                                .frame(minWidth: 20, maxWidth: .infinity, maxHeight: 1)
                        }
                    }

                    if #available(macOS 26.0, *) {
                        ToolbarItem(id: "preview.trailing", placement: .primaryAction) {
                            MediaPreviewTrailingToolbarView(header: mediaPreviewHeader)
                                .padding(.trailing, 8)
                        }
                        .sharedBackgroundVisibility(.hidden)
                    } else {
                        ToolbarItem(id: "preview.trailing", placement: .primaryAction) {
                            MediaPreviewTrailingToolbarView(header: mediaPreviewHeader)
                                .padding(.trailing, 8)
                        }
                    }
                } else {
                    // Seletor de modo (Print / Vídeo) à esquerda, separado da barra de endereços
                    if #available(macOS 26.0, *) {
                        ToolbarItem(id: "studio.mode", placement: .navigation) {
                            ToolbarModeToggle(selection: $vm.toolbarActionMode)
                                .disabled(vm.isBusy || vm.isRecordingFlow || vm.isCountdownActive)
                                .padding(.leading, 12)
                        }
                        .sharedBackgroundVisibility(.hidden)
                    } else {
                        ToolbarItem(id: "studio.mode", placement: .navigation) {
                            ToolbarModeToggle(selection: $vm.toolbarActionMode)
                                .disabled(vm.isBusy || vm.isRecordingFlow || vm.isCountdownActive)
                                .padding(.leading, 12)
                        }
                    }

                    if #available(macOS 26.0, *) {
                        ToolbarItem(id: "studio.address", placement: .principal) {
                            principalSourceBarView
                        }
                        .sharedBackgroundVisibility(.hidden)
                    } else {
                        ToolbarItem(id: "studio.address", placement: .principal) {
                            principalSourceBarView
                        }
                    }

                    if vm.availableUpdate != nil || vm.isUpdatingApp {
                        if #available(macOS 26.0, *) {
                            ToolbarItem(id: "studio.update", placement: .primaryAction) {
                                updateToolbarView
                            }
                            .sharedBackgroundVisibility(.hidden)
                        } else {
                            ToolbarItem(id: "studio.update", placement: .primaryAction) {
                                updateToolbarView
                            }
                        }
                    }

                    // Biblioteca unificada de sessões (prints + vídeos)
                    if #available(macOS 26.0, *) {
                        ToolbarItem(id: "studio.library", placement: .primaryAction) {
                            libraryToolbarButton
                        }
                        .sharedBackgroundVisibility(.hidden)
                    } else {
                        ToolbarItem(id: "studio.library", placement: .primaryAction) {
                            libraryToolbarButton
                        }
                    }

                    // Botão de ação principal (destaque #FF6543 ou vermelho durante gravação/captura)
                    if #available(macOS 26.0, *) {
                        ToolbarItem(id: "studio.primary", placement: .primaryAction) {
                            primaryActionButton
                                .padding(.trailing, 8)
                        }
                        .sharedBackgroundVisibility(.hidden)
                    } else {
                        ToolbarItem(id: "studio.primary", placement: .primaryAction) {
                            primaryActionButton
                                .padding(.trailing, 8)
                        }
                    }
                }
            }

            // Biblioteca fullscreen unificada de sessões (prints + vídeos)
            if vm.showLibraryOverlay {
                LibraryOverlayView(vm: vm)
                    .scaleEffect(isFullWindowContextActive ? 0.985 : 1.0)
                    .opacity(isFullWindowContextActive ? 0.45 : 1.0)
                    .allowsHitTesting(!isFullWindowContextActive)
                    .transition(.opacity)
                    .zIndex(22)
            }

            // Seletor de telas e janelas do desktop (estilo Sessões)
            if vm.showDesktopPickerOverlay {
                DesktopSourcePickerOverlayView(vm: vm)
                    .scaleEffect(isFullWindowContextActive ? 0.985 : 1.0)
                    .opacity(isFullWindowContextActive ? 0.45 : 1.0)
                    .allowsHitTesting(!isFullWindowContextActive)
                    .transition(.opacity)
                    .zIndex(24)
            }

            // Overlay contextual de tela inteira (estilo Apple Music, sobe de baixo para cima)
            switch activeFullWindowContext {
            case .flowEditor:
                FullWindowContextOverlay {
                    FlowReviewSheet(vm: vm, header: flowEditorHeader)
                }
                .zIndex(40)
            case .mediaPreview:
                FullWindowContextOverlay {
                    FullWindowMediaPreviewOverlay(vm: vm, header: mediaPreviewHeader)
                }
                .zIndex(40)
            case .none:
                EmptyView()
            }

            WindowCloseObserver(
                vm: vm,
                isFullWindowOverlay: isFullWindowContextActive,
                shouldCollapseSidebar: isContentBlocked
            )
            .frame(width: 0, height: 0)
        }
        .animation(.easeOut(duration: 0.2), value: vm.showLibraryOverlay)
        .animation(.easeOut(duration: 0.2), value: vm.showDesktopPickerOverlay)
        .animation(.timingCurve(0.22, 1.0, 0.36, 1.0, duration: 0.48), value: activeFullWindowContext)
        .quickLookPreview($vm.quickLookURL)
        .sheet(isPresented: $vm.showAdvancedSheet) {
            AdvancedOptionsSheet(vm: vm)
                .preferredColorScheme(vm.appAppearance.preferredColorScheme)
        }
        .sheet(isPresented: $vm.showRouteCrawlSheet) {
            RouteCrawlSheet(vm: vm)
                .preferredColorScheme(vm.appAppearance.preferredColorScheme)
        }
        .sheet(isPresented: $vm.showProjectsFolderOnboarding, onDismiss: {
            if UserDefaults.standard.string(forKey: "projectsLibraryDirectory") == nil {
                vm.confirmProjectsLibraryDirectory(vm.projectsLibraryDirectory)
            }
        }) {
            ProjectsFolderSetupSheet(vm: vm)
                .preferredColorScheme(vm.appAppearance.preferredColorScheme)
        }
        .onChange(of: vm.showFlowReviewSheet) { _, _ in
            vm.syncCameraPreviewState()
        }
        .onChange(of: vm.showLibraryOverlay) { _, visible in
            if !visible {
                vm.expandedLibraryPreview = nil
            }
            vm.syncCameraPreviewState()
        }
        .onChange(of: vm.showDesktopPickerOverlay) { _, _ in
            vm.syncCameraPreviewState()
        }
        .tint(.uishotBrand)
    }

    private var updateToolbarView: some View {
        Group {
            if let update = vm.availableUpdate {
                ToolbarPrimaryCapsuleButton(
                    title: "Atualizar v\(update.version)",
                    tint: .green,
                    isDisabled: false,
                    tooltip: "Atualizar uishot para v\(update.version) e reiniciar",
                    action: { vm.installAvailableUpdate() }
                )
                .padding(.trailing, 8)
            } else if vm.isUpdatingApp {
                HStack(spacing: 6) {
                    ProgressView()
                        .controlSize(.small)
                    if case .downloading(let progress, _) = vm.updateState, progress > 0 {
                        Text(String(format: "%.0f%%", progress * 100))
                            .font(.system(size: 11.5).monospacedDigit())
                            .foregroundStyle(.secondary)
                    } else {
                        Text("Atualizando…")
                            .font(.system(size: 11.5))
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(.horizontal, 12)
                .frame(height: ToolbarMetrics.controlHeight)
                .modifier(SafariToolbarCapsuleModifier())
                .padding(.trailing, 8)
            }
        }
    }

    private var libraryToolbarButton: some View {
        ToolbarLibraryCapsuleButton(
            count: vm.sessions.count,
            isActive: vm.showLibraryOverlay,
            isDisabled: vm.isRecordingFlow,
            action: {
                if vm.showLibraryOverlay {
                    vm.showLibraryOverlay = false
                } else {
                    vm.openLibraryOverview()
                }
            }
        )
        .padding(.trailing, 8)
    }

    private var primaryActionButton: some View {
        Group {
            if let remaining = vm.captureCountdownRemaining {
                ToolbarPrimaryCapsuleButton(
                    title: "Cancelar (\(remaining)s)",
                    tint: .red,
                    isDisabled: false,
                    tooltip: "Cancelar temporizador (Esc)",
                    action: { vm.cancelCaptureCountdown() }
                )
            } else if vm.toolbarActionMode == .record {
                if vm.isRecordingFlow {
                    ToolbarPrimaryCapsuleButton(
                        title: "Parar \(FlowExporter.formatDuration(vm.recordingElapsed))",
                        tint: .red,
                        isDisabled: false,
                        tooltip: "Encerrar gravação de vídeo e fluxo (⌘⇧G)",
                        action: { vm.stopFlowRecording() }
                    )
                } else {
                    ToolbarPrimaryCapsuleButton(
                        title: "Gravar",
                        tint: .uishotBrand,
                        isDisabled: !vm.canRecord,
                        tooltip: {
                            let base = vm.captureChannel == .desktop
                                ? "Gravar tela ou janela selecionada (⌘⇧G)"
                                : "Gravar fluxo em vídeo, GIF e prints (⌘⇧G)"
                            return vm.captureTimerDelay == .off ? base : "\(base) · temporizador \(vm.captureTimerDelay.shortLabel)"
                        }(),
                        action: { vm.startFlowRecording() }
                    )
                }
            } else {
                if vm.isBusy {
                    ToolbarPrimaryCapsuleButton(
                        title: "Cancelar",
                        tint: .red,
                        isDisabled: false,
                        tooltip: "Cancelar captura (⌘.)",
                        action: { vm.cancelCapture() }
                    )
                } else {
                    ToolbarPrimaryCapsuleButton(
                        title: "Capturar",
                        tint: .uishotBrand,
                        isDisabled: !vm.canCapture,
                        tooltip: vm.captureTimerDelay == .off
                            ? "Capturar lote de prints (⌘R)"
                            : "Capturar após \(vm.captureTimerDelay.shortLabel) (⌘R)",
                        action: { vm.startCapture() }
                    )
                }
            }
        }
    }

    private var principalSourceBarView: some View {
        HStack(spacing: 8) {
            ToolbarSourceChannelToggle(
                selection: vm.captureChannel,
                isDisabled: vm.isBusy || vm.isRecordingFlow || vm.isCountdownActive,
                onSelect: { channel in
                    if channel == .desktop && vm.captureChannel == .desktop {
                        if vm.showDesktopPickerOverlay {
                            vm.showDesktopPickerOverlay = false
                        } else {
                            vm.openDesktopPicker()
                        }
                    } else {
                        vm.selectCaptureChannel(channel)
                    }
                }
            )

            if vm.captureChannel == .desktop {
                desktopTargetBarView
            } else {
                addressBarView
            }
        }
    }

    private var desktopTargetBarView: some View {
        DesktopTargetBar(
            target: vm.desktopTarget,
            isPickerOpen: vm.showDesktopPickerOverlay,
            isDisabled: vm.isBusy || vm.isRecordingFlow || vm.isCountdownActive,
            onTogglePicker: {
                if vm.showDesktopPickerOverlay {
                    vm.showDesktopPickerOverlay = false
                } else {
                    vm.openDesktopPicker()
                }
            },
            onRefresh: {
                if vm.showDesktopPickerOverlay {
                    vm.refreshDesktopSources()
                } else if vm.desktopTarget?.isWindow == true {
                    vm.startDesktopWindowPreview()
                } else {
                    vm.openDesktopPicker()
                }
            }
        )
    }

    private var addressBarView: some View {
        SafariAddressField(
            text: $vm.urlText,
            isEditing: $vm.isEditingAddress,
            placeholder: "Entre em um site ou em um endereço localhost",
            focusTrigger: vm.focusUrlTrigger,
            canGoBack: vm.isLiveActive && vm.canGoBack,
            canGoForward: vm.isLiveActive && vm.canGoForward,
            canReload: !vm.urlText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
            onGoBack: {
                vm.goBack()
            },
            onGoForward: {
                vm.goForward()
            },
            onSubmit: {
                vm.showLibraryOverlay = false
                vm.loadUrlInPreview()
            },
            onReload: {
                vm.showLibraryOverlay = false
                if vm.isLiveActive {
                    vm.reloadPreview()
                } else {
                    vm.loadUrlInPreview()
                }
            }
        )
    }
}

private enum ToolbarMetrics {
    static var controlHeight: CGFloat {
        if #available(macOS 26.0, *) {
            return 36
        } else {
            return 32
        }
    }

    static let modeInnerPadding: CGFloat = 3

    static var modeInnerHeight: CGFloat {
        controlHeight - modeInnerPadding * 2
    }
}

private struct SafariToolbarCapsuleModifier: ViewModifier {
    var isHighlighted: Bool = false

    func body(content: Content) -> some View {
        if #available(macOS 26.0, *) {
            content
                .glassEffect(.regular, in: .capsule)
        } else {
            content
                .background(
                    Capsule(style: .continuous)
                        .fill(Color.primary.opacity(isHighlighted ? 0.08 : 0.05))
                )
                .overlay(
                    Capsule(style: .continuous)
                        .strokeBorder(Color.primary.opacity(0.11), lineWidth: 1)
                )
        }
    }
}

private struct ToolbarLibraryCapsuleButton: View {
    let count: Int
    let isActive: Bool
    let isDisabled: Bool
    let action: () -> Void

    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: "square.grid.2x2")
                    .font(.system(size: 12.5, weight: isActive ? .semibold : .medium))
                Text("Sessões")
                    .font(.system(size: 12.5, weight: isActive ? .semibold : .medium))
                if count > 0 {
                    Text("\(count)")
                        .font(.system(size: 10, weight: .bold).monospacedDigit())
                        .foregroundStyle(isActive ? Color.uishotBrand : .white)
                        .padding(.horizontal, 5.5)
                        .padding(.vertical, 1.5)
                        .background(
                            Capsule(style: .continuous)
                                .fill(isActive ? Color.white : Color.uishotBrand)
                        )
                }
            }
            .foregroundStyle(isActive ? .white : (isDisabled ? .secondary : .primary))
            .padding(.horizontal, 12)
            .frame(height: ToolbarMetrics.controlHeight)
            .background {
                if isActive {
                    Capsule(style: .continuous)
                        .fill(Color.uishotBrand)
                        .overlay(
                            Capsule(style: .continuous)
                                .strokeBorder(Color.white.opacity(0.22), lineWidth: 0.75)
                        )
                        .shadow(color: .black.opacity(0.18), radius: 2.5, y: 1)
                }
            }
            .modifier(SafariToolbarOptionalGlassModifier(enabled: !isActive, isHighlighted: isHovered && !isDisabled))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .disabled(isDisabled)
        .onHover { hovering in
            isHovered = hovering
        }
        .help(isActive ? "Fechar sessões (Esc)" : "Abrir biblioteca de sessões (prints e vídeos) (⌘G)")
    }
}

private struct SafariToolbarOptionalGlassModifier: ViewModifier {
    let enabled: Bool
    let isHighlighted: Bool

    func body(content: Content) -> some View {
        if enabled {
            content.modifier(SafariToolbarCapsuleModifier(isHighlighted: isHighlighted))
        } else {
            content
        }
    }
}

private struct ToolbarPrimaryCapsuleButton: View {
    let title: String
    let tint: Color
    let isDisabled: Bool
    let tooltip: String
    let action: () -> Void

    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 13, weight: .semibold).monospacedDigit())
                .foregroundStyle(isDisabled ? Color.primary.opacity(0.42) : Color.white)
                .padding(.horizontal, 14)
                .frame(minWidth: 96, minHeight: ToolbarMetrics.controlHeight, maxHeight: ToolbarMetrics.controlHeight)
                .background(
                    Capsule(style: .continuous)
                        .fill(isDisabled ? Color.primary.opacity(0.08) : tint.opacity(isHovered ? 0.90 : 1.0))
                )
                .overlay(
                    Capsule(style: .continuous)
                        .strokeBorder(
                            isDisabled ? Color.primary.opacity(0.10) : Color.white.opacity(0.22),
                            lineWidth: 0.75
                        )
                )
                .shadow(color: isDisabled ? .clear : .black.opacity(0.16), radius: 3, y: 1)
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .disabled(isDisabled)
        .onHover { hovering in
            isHovered = hovering
        }
        .help(tooltip)
    }
}

private struct ToolbarSourceChannelToggle: View {
    let selection: CaptureSourceChannel
    let isDisabled: Bool
    let onSelect: (CaptureSourceChannel) -> Void
    @Namespace private var channelNamespace

    var body: some View {
        HStack(spacing: 2) {
            channelButton(channel: .browser, icon: "globe", tooltip: "Navegador (capturar sites e localhost)")
            channelButton(channel: .desktop, icon: "macwindow.on.rectangle", tooltip: "Tela ou janela do desktop")
        }
        .padding(ToolbarMetrics.modeInnerPadding)
        .frame(height: ToolbarMetrics.controlHeight)
        .modifier(SafariToolbarCapsuleModifier())
        .opacity(isDisabled ? 0.55 : 1.0)
        .disabled(isDisabled)
    }

    private func channelButton(channel: CaptureSourceChannel, icon: String, tooltip: String) -> some View {
        let isSelected = selection == channel
        return Button {
            withAnimation(.spring(response: 0.22, dampingFraction: 0.85)) {
                onSelect(channel)
            }
        } label: {
            Image(systemName: icon)
                .font(.system(size: 13, weight: isSelected ? .semibold : .medium))
                .foregroundStyle(isSelected ? .white : .primary)
                .frame(width: 34, height: ToolbarMetrics.modeInnerHeight)
                .background {
                    if isSelected {
                        Capsule(style: .continuous)
                            .fill(Color.uishotBrand)
                            .shadow(color: .black.opacity(0.18), radius: 2, y: 1)
                            .matchedGeometryEffect(id: "toolbarChannelActive", in: channelNamespace)
                    }
                }
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? [.isSelected] : [])
        .help(tooltip)
    }
}

private struct DesktopTargetBar: View {
    let target: DesktopCaptureTarget?
    let isPickerOpen: Bool
    let isDisabled: Bool
    let onTogglePicker: () -> Void
    let onRefresh: () -> Void

    @State private var isHovered = false
    @State private var isRefreshHovered = false

    var body: some View {
        HStack(spacing: 8) {
            Button(action: onTogglePicker) {
                HStack(spacing: 8) {
                    if let icon = target?.icon {
                        Image(nsImage: icon)
                            .resizable()
                            .scaledToFit()
                            .frame(width: 18, height: 18)
                            .cornerRadius(4)
                    } else {
                        Image(systemName: target?.sfSymbolName ?? "macwindow.on.rectangle")
                            .font(.system(size: 12.5, weight: .medium))
                            .foregroundStyle(target != nil ? Color.uishotAccent : .secondary)
                    }

                    if let target {
                        Text(target.displayName)
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(.primary)
                            .lineLimit(1)
                            .truncationMode(.tail)

                        Text(target.subtitle)
                            .font(.system(size: 11.5).monospacedDigit())
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    } else {
                        Text("Escolher janela ou tela…")
                            .font(.system(size: 13))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }

                    Spacer(minLength: 4)

                    HStack(spacing: 4) {
                        Text(isPickerOpen ? "Fechar" : "Trocar")
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle(.secondary)
                        Image(systemName: isPickerOpen ? "chevron.up" : "chevron.down")
                            .font(.system(size: 9.5, weight: .semibold))
                            .foregroundStyle(.secondary)
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(isDisabled)
            .onHover { hovering in
                isHovered = hovering
            }
            .help("Escolher janela ou tela para captura")

            Button(action: onRefresh) {
                Image(systemName: "arrow.clockwise")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(isRefreshHovered ? Color.primary : Color.secondary)
                    .frame(width: 26, height: 26)
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .disabled(isDisabled)
            .onHover { hovering in
                isRefreshHovered = hovering
            }
            .help("Atualizar captura / lista")
        }
        .padding(.leading, 14)
        .padding(.trailing, 10)
        .frame(minWidth: 300, idealWidth: 440, maxWidth: 540, minHeight: ToolbarMetrics.controlHeight, maxHeight: ToolbarMetrics.controlHeight)
        .modifier(AddressBarSurfaceModifier(isEditing: isPickerOpen || isHovered))
        .overlay(
            Capsule(style: .continuous)
                .strokeBorder(
                    isPickerOpen ? Color.uishotAccent : Color.clear,
                    lineWidth: 2
                )
        )
    }
}

private struct ToolbarModeToggle: View {
    @Binding var selection: ToolbarActionMode
    @Namespace private var modeNamespace

    var body: some View {
        HStack(spacing: 2) {
            modeButton(mode: .capture, icon: "camera", tooltip: "Modo Print (captura de telas)")
            modeButton(mode: .record, icon: "video", tooltip: "Modo Vídeo (fluxo, GIF e áudio)")
        }
        .padding(ToolbarMetrics.modeInnerPadding)
        .frame(height: ToolbarMetrics.controlHeight)
        .modifier(SafariToolbarCapsuleModifier())
    }

    private func modeButton(mode: ToolbarActionMode, icon: String, tooltip: String) -> some View {
        let isSelected = selection == mode
        return Button {
            withAnimation(.spring(response: 0.22, dampingFraction: 0.85)) {
                selection = mode
            }
        } label: {
            Image(systemName: icon)
                .font(.system(size: 13.5, weight: isSelected ? .semibold : .medium))
                .foregroundStyle(isSelected ? .white : .primary)
                .frame(width: 38, height: ToolbarMetrics.modeInnerHeight)
                .background {
                    if isSelected {
                        Capsule(style: .continuous)
                            .fill(Color.uishotBrand)
                            .shadow(color: .black.opacity(0.18), radius: 2, y: 1)
                            .matchedGeometryEffect(id: "toolbarModeActive", in: modeNamespace)
                    }
                }
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? [.isSelected] : [])
        .help(tooltip)
    }
}

private struct AddressBarSurfaceModifier: ViewModifier {
    let isEditing: Bool

    func body(content: Content) -> some View {
        if #available(macOS 26.0, *) {
            content
                .glassEffect(.regular, in: .capsule)
        } else {
            content
                .background(
                    Capsule(style: .continuous)
                        .fill(Color.primary.opacity(isEditing ? 0.06 : 0.04))
                )
                .overlay(
                    Capsule(style: .continuous)
                        .strokeBorder(
                            isEditing ? Color.clear : Color.primary.opacity(0.10),
                            lineWidth: 1
                        )
                )
        }
    }
}

private struct AddressNavButton: View {
    let systemName: String
    let tooltip: String
    let isEnabled: Bool
    let action: () -> Void

    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundStyle(
                    isEnabled
                        ? (isHovered ? Color.primary : Color.secondary)
                        : Color.secondary.opacity(0.48)
                )
                .frame(width: 26, height: 26)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .disabled(!isEnabled)
        .onHover { hovering in
            isHovered = hovering
        }
        .help(tooltip)
    }
}

private struct SafariAddressField: View {
    @Binding var text: String
    @Binding var isEditing: Bool
    let placeholder: String
    let focusTrigger: Int
    let canGoBack: Bool
    let canGoForward: Bool
    let canReload: Bool
    let onGoBack: () -> Void
    let onGoForward: () -> Void
    let onSubmit: () -> Void
    let onReload: () -> Void

    @State private var focusRequestId = 0
    @State private var isReloadHovered = false
    @Namespace private var globeNamespace

    var body: some View {
        ZStack {
            // Estado sem foco: globo + texto centralizados entre < > e Atualizar.
            if !isEditing {
                HStack(spacing: 6) {
                    Image(systemName: "globe")
                        .font(.system(size: 12.5))
                        .foregroundStyle(.secondary)
                        .matchedGeometryEffect(id: "addressGlobe", in: globeNamespace)
                    Text(text.isEmpty ? placeholder : text)
                        .font(.system(size: 13))
                        .foregroundStyle(text.isEmpty ? .secondary : .primary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                .padding(.leading, 64)
                .padding(.trailing, 38)
                .allowsHitTesting(false)
            }

            // Camada real: < > à esquerda, campo de endereço no centro e Atualizar à direita.
            HStack(spacing: 6) {
                HStack(spacing: 1) {
                    AddressNavButton(
                        systemName: "chevron.left",
                        tooltip: "Voltar (⌘[)",
                        isEnabled: canGoBack,
                        action: onGoBack
                    )
                    AddressNavButton(
                        systemName: "chevron.right",
                        tooltip: "Avançar (⌘])",
                        isEnabled: canGoForward,
                        action: onGoForward
                    )
                }

                Rectangle()
                    .fill(Color.primary.opacity(0.12))
                    .frame(width: 1, height: 15)
                    .padding(.horizontal, 1)

                HStack(spacing: 6) {
                    if isEditing {
                        Image(systemName: "globe")
                            .font(.system(size: 12.5))
                            .foregroundStyle(.secondary)
                            .matchedGeometryEffect(id: "addressGlobe", in: globeNamespace)
                    } else {
                        Color.clear
                            .frame(width: 14, height: 14)
                    }

                    ZStack(alignment: .leading) {
                        if isEditing && text.isEmpty {
                            Text(placeholder)
                                .font(.system(size: 13))
                                .foregroundStyle(.secondary.opacity(0.55))
                                .lineLimit(1)
                                .allowsHitTesting(false)
                        }

                        AddressNSTextField(
                            text: $text,
                            isEditing: $isEditing,
                            focusRequestId: focusRequestId,
                            onSubmit: onSubmit
                        )
                        .frame(height: 20)
                        .opacity(isEditing ? 1 : 0.001)
                    }
                }
                .contentShape(Rectangle())
                .onTapGesture {
                    if !isEditing {
                        withAnimation(.easeOut(duration: 0.18)) {
                            isEditing = true
                        }
                    }
                    focusRequestId += 1
                }

                Button(action: onReload) {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(
                            canReload
                                ? (isReloadHovered ? Color.primary : Color.secondary)
                                : Color.secondary.opacity(0.48)
                        )
                        .frame(width: 26, height: 26)
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .disabled(!canReload)
                .onHover { hovering in
                    isReloadHovered = hovering
                }
                .help("Atualizar página (⌘⇧R)")
            }
            .padding(.leading, 10)
            .padding(.trailing, 10)
        }
        .frame(minWidth: 320, idealWidth: 480, maxWidth: 580, minHeight: ToolbarMetrics.controlHeight, maxHeight: ToolbarMetrics.controlHeight)
        .modifier(AddressBarSurfaceModifier(isEditing: isEditing))
        .overlay(
            Capsule(style: .continuous)
                .strokeBorder(
                    isEditing ? Color.uishotAccent : Color.clear,
                    lineWidth: 2
                )
        )
        .onChange(of: focusTrigger) { _, _ in
            withAnimation(.easeOut(duration: 0.18)) {
                isEditing = true
            }
            focusRequestId += 1
        }
    }
}

private final class FocusAwareTextField: NSTextField {
    var onFocusChange: ((Bool) -> Void)?

    override func mouseDown(with event: NSEvent) {
        onFocusChange?(true)
        super.mouseDown(with: event)
    }

    override func becomeFirstResponder() -> Bool {
        let ok = super.becomeFirstResponder()
        if ok {
            onFocusChange?(true)
            if !stringValue.isEmpty {
                DispatchQueue.main.async { [weak self] in
                    self?.currentEditor()?.selectAll(nil)
                }
            }
        }
        return ok
    }
}

private struct AddressNSTextField: NSViewRepresentable {
    @Binding var text: String
    @Binding var isEditing: Bool
    let focusRequestId: Int
    let onSubmit: () -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }

    func makeNSView(context: Context) -> FocusAwareTextField {
        let field = FocusAwareTextField()
        field.delegate = context.coordinator
        field.isBordered = false
        field.drawsBackground = false
        field.focusRingType = .none
        field.font = .systemFont(ofSize: 13)
        field.usesSingleLineMode = true
        field.cell?.isScrollable = true
        field.cell?.wraps = false
        field.alignment = .left
        field.placeholderString = ""
        field.stringValue = text
        field.onFocusChange = { [weak coordinator = context.coordinator] focused in
            coordinator?.setEditing(focused)
        }
        return field
    }

    func updateNSView(_ nsView: FocusAwareTextField, context: Context) {
        context.coordinator.parent = self
        nsView.onFocusChange = { [weak coordinator = context.coordinator] focused in
            coordinator?.setEditing(focused)
        }
        if !isEditing && nsView.currentEditor() == nil && nsView.stringValue != text {
            nsView.stringValue = text
        }
        if context.coordinator.lastFocusRequestId != focusRequestId {
            context.coordinator.lastFocusRequestId = focusRequestId
            DispatchQueue.main.async {
                guard let window = nsView.window else { return }
                window.makeFirstResponder(nsView)
                context.coordinator.setEditing(true)
                if !nsView.stringValue.isEmpty {
                    nsView.currentEditor()?.selectAll(nil)
                }
            }
        }
    }

    final class Coordinator: NSObject, NSTextFieldDelegate {
        var parent: AddressNSTextField
        var lastFocusRequestId: Int = 0

        init(_ parent: AddressNSTextField) {
            self.parent = parent
        }

        func setEditing(_ editing: Bool) {
            if self.parent.isEditing == editing { return }
            DispatchQueue.main.async {
                if self.parent.isEditing == editing { return }
                withAnimation(.easeOut(duration: 0.16)) {
                    self.parent.isEditing = editing
                }
            }
        }

        func controlTextDidBeginEditing(_ obj: Notification) {
            setEditing(true)
        }

        func controlTextDidChange(_ obj: Notification) {
            guard let field = obj.object as? NSTextField else { return }
            let value = field.stringValue
            if self.parent.text != value {
                self.parent.text = value
            }
        }

        func controlTextDidEndEditing(_ obj: Notification) {
            setEditing(false)
        }

        func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
            if commandSelector == #selector(NSResponder.insertNewline(_:)) {
                let submitted = textView.string
                self.parent.text = submitted
                setEditing(false)
                control.window?.makeFirstResponder(nil)
                self.parent.onSubmit()
                return true
            }
            if commandSelector == #selector(NSResponder.cancelOperation(_:)) {
                if let field = control as? NSTextField {
                    field.stringValue = self.parent.text
                }
                setEditing(false)
                control.window?.makeFirstResponder(nil)
                return true
            }
            return false
        }
    }
}

private struct WindowCloseObserver: NSViewRepresentable {
    let vm: StudioViewModel
    let isFullWindowOverlay: Bool
    let shouldCollapseSidebar: Bool

    func makeCoordinator() -> WindowDelegateProxy {
        WindowDelegateProxy(vm: vm)
    }

    func makeNSView(context: Context) -> NSView {
        let view = NSView(frame: .zero)
        let overlayActive = isFullWindowOverlay
        let shouldCollapse = shouldCollapseSidebar
        let proxy = context.coordinator
        DispatchQueue.main.async {
            attach(to: view.window, proxy: proxy)
            applyTitlebarStyle(to: view.window, overlayActive: overlayActive)
            syncSidebarCollapse(in: view.window, shouldCollapse: shouldCollapse, proxy: proxy)
        }
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        context.coordinator.vm = vm
        let overlayActive = isFullWindowOverlay
        let shouldCollapse = shouldCollapseSidebar
        let proxy = context.coordinator
        DispatchQueue.main.async {
            attach(to: nsView.window, proxy: proxy)
            applyTitlebarStyle(to: nsView.window, overlayActive: overlayActive)
            syncSidebarCollapse(in: nsView.window, shouldCollapse: shouldCollapse, proxy: proxy)
        }
    }

    @MainActor
    private func syncSidebarCollapse(in window: NSWindow?, shouldCollapse: Bool, proxy: WindowDelegateProxy) {
        guard let window, shouldCollapse != proxy.lastShouldCollapseSidebar else { return }
        proxy.lastShouldCollapseSidebar = shouldCollapse

        guard let splitVC = findSplitViewController(in: window),
              let sidebarItem = splitVC.splitViewItems.first(where: { $0.behavior == .sidebar })
                ?? splitVC.splitViewItems.first else {
            return
        }

        if shouldCollapse {
            proxy.sidebarWasCollapsedBeforeOverlay = sidebarItem.isCollapsed
            if !sidebarItem.isCollapsed {
                splitVC.toggleSidebar(nil)
            }
        } else {
            if !proxy.sidebarWasCollapsedBeforeOverlay && sidebarItem.isCollapsed {
                splitVC.toggleSidebar(nil)
            }
        }
    }

    @MainActor
    private func findSplitViewController(in window: NSWindow) -> NSSplitViewController? {
        if let rootVC = window.contentViewController,
           let found = findSplitVC(in: rootVC) {
            return found
        }
        if let rootView = window.contentView {
            return findSplitVC(in: rootView)
        }
        return nil
    }

    @MainActor
    private func findSplitVC(in controller: NSViewController) -> NSSplitViewController? {
        if let split = controller as? NSSplitViewController, split.splitViewItems.count >= 2 {
            return split
        }
        for child in controller.children {
            if let found = findSplitVC(in: child) {
                return found
            }
        }
        return nil
    }

    @MainActor
    private func findSplitVC(in view: NSView) -> NSSplitViewController? {
        if let splitView = view as? NSSplitView,
           let splitVC = splitView.delegate as? NSSplitViewController,
           splitVC.splitViewItems.count >= 2 {
            return splitVC
        }
        for subview in view.subviews {
            if let found = findSplitVC(in: subview) {
                return found
            }
        }
        return nil
    }

    private func applyTitlebarStyle(to window: NSWindow?, overlayActive: Bool) {
        guard let window else { return }
        window.titlebarSeparatorStyle = overlayActive ? .none : .automatic
        for item in window.toolbar?.items ?? [] {
            let isSidebar = item.itemIdentifier == .toggleSidebar
                || item.itemIdentifier.rawValue.localizedCaseInsensitiveContains("sidebar")
            guard isSidebar else { continue }
            if #available(macOS 15.0, *) {
                item.isHidden = overlayActive
            } else {
                item.view?.isHidden = overlayActive
            }
        }
    }

    private func attach(to window: NSWindow?, proxy: WindowDelegateProxy) {
        guard let window else { return }
        if window.delegate === proxy { return }
        proxy.previousDelegate = window.delegate
        window.delegate = proxy
    }
}

private final class WindowDelegateProxy: NSObject, NSWindowDelegate {
    var vm: StudioViewModel
    weak var previousDelegate: NSWindowDelegate?
    var lastShouldCollapseSidebar: Bool = false
    var sidebarWasCollapsedBeforeOverlay: Bool = false

    init(vm: StudioViewModel) {
        self.vm = vm
    }

    override func responds(to aSelector: Selector!) -> Bool {
        if aSelector == #selector(NSWindowDelegate.windowShouldClose(_:)) {
            return true
        }
        if let prev = previousDelegate, prev.responds(to: aSelector) {
            return true
        }
        return super.responds(to: aSelector)
    }

    override func forwardingTarget(for aSelector: Selector!) -> Any? {
        if aSelector == #selector(NSWindowDelegate.windowShouldClose(_:)) {
            return nil
        }
        if let prev = previousDelegate, prev.responds(to: aSelector) {
            return prev
        }
        return super.forwardingTarget(for: aSelector)
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        MainActor.assumeIsolated {
            vm.confirmCloseAndSaveIfNeeded(for: sender)
        }
    }
}
