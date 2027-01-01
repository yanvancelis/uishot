import AppKit
import QuickLook
import SwiftUI

struct ContentView: View {
    @Bindable var vm: StudioViewModel

    private var isOverlayPresented: Bool {
        vm.showCapturesOverlay || vm.showFlowReviewSheet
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
                    if vm.isBusy || !vm.shots.isEmpty {
                        FloatingCaptureStackView(vm: vm)
                            .padding(.trailing, 22)
                            .padding(.bottom, 22)
                            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
                            .transition(.scale(scale: 0.88).combined(with: .opacity))
                    }
                }
                .animation(.spring(response: 0.3, dampingFraction: 0.8), value: vm.isBusy || !vm.shots.isEmpty)
            }
            .allowsHitTesting(!isOverlayPresented)
            .toolbar {
                if #available(macOS 26.0, *) {
                    ToolbarItem(placement: .principal) {
                        addressBarView
                    }
                    .sharedBackgroundVisibility(.hidden)
                } else {
                    ToolbarItem(placement: .principal) {
                        addressBarView
                    }
                }

                if vm.availableUpdate != nil || vm.isUpdatingApp {
                    ToolbarItem(placement: .primaryAction) {
                        Group {
                            if let update = vm.availableUpdate {
                                Button {
                                    vm.installAvailableUpdate()
                                } label: {
                                    Label("Atualizar v\(update.version)", systemImage: "arrow.down.circle.fill")
                                        .padding(.horizontal, 6)
                                }
                                .buttonStyle(.borderedProminent)
                                .tint(.green)
                                .help("Atualizar uishot para v\(update.version) e reiniciar")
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
                                .padding(.horizontal, 8)
                            }
                        }
                        .opacity(vm.showCapturesOverlay ? 0 : 1)
                        .allowsHitTesting(!isOverlayPresented)
                    }
                }

                // Seletor de modo (Print / Vídeo) separado do botão de ação, no mesmo estilo da Escala na sidebar
                if #available(macOS 26.0, *) {
                    ToolbarItem(placement: .primaryAction) {
                        ToolbarModeToggle(selection: $vm.toolbarActionMode)
                            .disabled(vm.isBusy || vm.isRecordingFlow)
                            .padding(.trailing, 10)
                            .opacity(vm.showCapturesOverlay ? 0 : 1)
                            .allowsHitTesting(!isOverlayPresented)
                    }
                    .sharedBackgroundVisibility(.hidden)
                } else {
                    ToolbarItem(placement: .primaryAction) {
                        ToolbarModeToggle(selection: $vm.toolbarActionMode)
                            .disabled(vm.isBusy || vm.isRecordingFlow)
                            .padding(.trailing, 10)
                            .opacity(vm.showCapturesOverlay ? 0 : 1)
                            .allowsHitTesting(!isOverlayPresented)
                    }
                }

                // Botão de ação principal (destaque #FF6543 ou vermelho durante gravação/captura)
                if #available(macOS 26.0, *) {
                    ToolbarItem(placement: .primaryAction) {
                        primaryActionButton
                    }
                    .sharedBackgroundVisibility(.hidden)
                } else {
                    ToolbarItem(placement: .primaryAction) {
                        primaryActionButton
                    }
                }
            }

            // Overlay fullscreen sobre toda a janela do app (sidebar + preview)
            if vm.showCapturesOverlay {
                CapturesOverlayView(vm: vm)
                    .transition(.opacity)
                    .zIndex(20)
            }

            // Ilha de edição fullscreen do fluxo gravado
            if vm.showFlowReviewSheet {
                FlowReviewSheet(vm: vm)
                    .transition(.opacity)
                    .zIndex(25)
            }

            WindowCloseObserver(vm: vm)
                .frame(width: 0, height: 0)
        }
        .animation(.easeOut(duration: 0.2), value: vm.showCapturesOverlay)
        .animation(.easeOut(duration: 0.2), value: vm.showFlowReviewSheet)
        .quickLookPreview($vm.quickLookURL)
        .sheet(isPresented: $vm.showAdvancedSheet) {
            AdvancedOptionsSheet(vm: vm)
        }
        .sheet(isPresented: $vm.showRouteCrawlSheet) {
            RouteCrawlSheet(vm: vm)
        }
        .onChange(of: vm.showFlowReviewSheet) { _, _ in
            vm.syncCameraPreviewState()
        }
        .tint(.uishotBrand)
    }

    private var primaryActionButton: some View {
        Group {
            if vm.toolbarActionMode == .record {
                if vm.isRecordingFlow {
                    Button {
                        vm.stopFlowRecording()
                    } label: {
                        Text("Parar \(FlowExporter.formatDuration(vm.recordingElapsed))")
                            .font(.system(size: 13, weight: .semibold).monospacedDigit())
                            .frame(minWidth: 88)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(.red)
                    .help("Encerrar gravação de vídeo e fluxo (⌘⇧G)")
                } else {
                    Button {
                        vm.startFlowRecording()
                    } label: {
                        Text("Gravar")
                            .font(.system(size: 13, weight: .semibold))
                            .frame(minWidth: 88)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(.uishotBrand)
                    .disabled(!vm.isLiveActive)
                    .help("Gravar fluxo em vídeo, GIF e prints (⌘⇧G)")
                }
            } else {
                if vm.isBusy {
                    Button {
                        vm.cancelCapture()
                    } label: {
                        Text("Cancelar")
                            .font(.system(size: 13, weight: .semibold))
                            .frame(minWidth: 88)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(.red)
                    .help("Cancelar captura (⌘.)")
                } else {
                    Button {
                        vm.startCapture()
                    } label: {
                        Text("Capturar")
                            .font(.system(size: 13, weight: .semibold))
                            .frame(minWidth: 88)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(.uishotBrand)
                    .disabled(!vm.canCapture)
                    .help("Capturar lote de prints (⌘R)")
                }
            }
        }
        .opacity(isOverlayPresented ? 0 : 1)
        .allowsHitTesting(!isOverlayPresented)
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
                vm.loadUrlInPreview()
            },
            onReload: {
                if vm.isLiveActive {
                    vm.reloadPreview()
                } else {
                    vm.loadUrlInPreview()
                }
            }
        )
        .opacity(isOverlayPresented ? 0 : 1)
        .allowsHitTesting(!isOverlayPresented)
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
        .padding(2.5)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(Color.primary.opacity(0.08))
        )
    }

    private func modeButton(mode: ToolbarActionMode, icon: String, tooltip: String) -> some View {
        let isSelected = selection == mode
        return Button {
            withAnimation(.spring(response: 0.22, dampingFraction: 0.85)) {
                selection = mode
            }
        } label: {
            Image(systemName: icon)
                .font(.system(size: 12.5, weight: isSelected ? .semibold : .medium))
                .foregroundStyle(isSelected ? .white : .primary)
                .frame(width: 32, height: 26)
                .background {
                    if isSelected {
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .fill(Color.uishotBrand)
                            .shadow(color: .black.opacity(0.18), radius: 2, y: 1)
                            .matchedGeometryEffect(id: "toolbarModeActive", in: modeNamespace)
                    }
                }
                .contentShape(Rectangle())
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
                        : Color.secondary.opacity(0.32)
                )
                .frame(width: 22, height: 22)
                .background(
                    Circle()
                        .fill(isEnabled && isHovered ? Color.primary.opacity(0.08) : Color.clear)
                )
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
                    .frame(width: 1, height: 16)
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
                                .foregroundStyle(.secondary.opacity(0.38))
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
                                : Color.secondary.opacity(0.35)
                        )
                        .frame(width: 22, height: 22)
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .disabled(!canReload)
                .onHover { hovering in
                    isReloadHovered = hovering
                }
                .help("Atualizar página (⌘⇧R)")
            }
            .padding(.leading, 8)
            .padding(.trailing, 8)
        }
        .frame(minWidth: 320, idealWidth: 480, maxWidth: 580, minHeight: 34, maxHeight: 34)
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

    func makeCoordinator() -> WindowDelegateProxy {
        WindowDelegateProxy(vm: vm)
    }

    func makeNSView(context: Context) -> NSView {
        let view = NSView(frame: .zero)
        DispatchQueue.main.async {
            attach(to: view.window, proxy: context.coordinator)
        }
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        context.coordinator.vm = vm
        DispatchQueue.main.async {
            attach(to: nsView.window, proxy: context.coordinator)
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
