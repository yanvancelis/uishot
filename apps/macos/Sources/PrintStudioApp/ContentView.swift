import QuickLook
import SwiftUI

struct ContentView: View {
    @Bindable var vm: StudioViewModel
    @FocusState private var urlFocused: Bool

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
            .allowsHitTesting(!vm.showCapturesOverlay)
            .toolbar {
                ToolbarItem(placement: .principal) {
                    SafariAddressField(
                        text: $vm.urlText,
                        placeholder: "Digite um site ou localhost:3000",
                        isFocused: $urlFocused,
                        onSubmit: {
                            vm.loadUrlInPreview()
                        }
                    )
                    .opacity(vm.showCapturesOverlay ? 0 : 1)
                    .allowsHitTesting(!vm.showCapturesOverlay)
                }

                ToolbarItem(placement: .primaryAction) {
                    Group {
                        if vm.isBusy {
                            Button {
                                vm.cancelCapture()
                            } label: {
                                Label("Cancelar", systemImage: "stop.circle.fill")
                                    .padding(.horizontal, 6)
                            }
                            .tint(.red)
                            .help("Cancelar captura (⌘.)")
                        } else {
                            Button {
                                vm.startCapture()
                            } label: {
                                Label("Capturar", systemImage: "camera")
                                    .padding(.horizontal, 6)
                            }
                            .buttonStyle(.borderedProminent)
                            .disabled(!vm.canCapture)
                            .help("Capturar lote (⌘R)")
                        }
                    }
                    .opacity(vm.showCapturesOverlay ? 0 : 1)
                    .allowsHitTesting(!vm.showCapturesOverlay)
                }
            }

            // Overlay fullscreen sobre toda a janela do app (sidebar + preview)
            if vm.showCapturesOverlay {
                CapturesOverlayView(vm: vm)
                    .transition(.opacity)
                    .zIndex(20)
            }
        }
        .animation(.easeOut(duration: 0.2), value: vm.showCapturesOverlay)
        .quickLookPreview($vm.quickLookURL)
        .sheet(isPresented: $vm.showAdvancedSheet) {
            AdvancedOptionsSheet(vm: vm)
        }
        .onChange(of: vm.focusUrlTrigger) { _, _ in
            urlFocused = true
        }
    }
}

private struct SafariAddressField: View {
    @Binding var text: String
    let placeholder: String
    var isFocused: FocusState<Bool>.Binding
    let onSubmit: () -> Void

    var body: some View {
        let focused = isFocused.wrappedValue
        ZStack(alignment: focused ? .leading : .center) {
            // Estado sem foco: globo + URL/placeholder centralizados como no Safari.
            if !focused {
                HStack(spacing: 6) {
                    Image(systemName: "globe")
                        .font(.system(size: 12.5))
                        .foregroundStyle(.secondary)
                    Text(text.isEmpty ? placeholder : text)
                        .font(.system(size: 13))
                        .foregroundStyle(text.isEmpty ? .secondary : .primary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                .allowsHitTesting(false)
                .transition(.opacity)
            }

            // Campo real sempre alinhado à esquerda (cursor `|` sempre no início ao lado do globo).
            HStack(spacing: 8) {
                Image(systemName: "globe")
                    .font(.system(size: 12.5))
                    .foregroundStyle(.secondary)
                    .opacity(focused ? 1 : 0)

                ZStack(alignment: .leading) {
                    if focused && text.isEmpty {
                        Text(placeholder)
                            .font(.system(size: 13))
                            .foregroundStyle(.secondary.opacity(0.45))
                            .lineLimit(1)
                            .allowsHitTesting(false)
                    }

                    TextField("", text: $text)
                        .textFieldStyle(.plain)
                        .font(.system(size: 13))
                        .multilineTextAlignment(.leading)
                        .focused(isFocused)
                        .opacity(focused ? 1 : 0.01)
                        .onSubmit {
                            onSubmit()
                            isFocused.wrappedValue = false
                        }
                }
            }
        }
        .padding(.horizontal, 12)
        .frame(minWidth: 300, idealWidth: 440, maxWidth: 540, minHeight: 26)
        .contentShape(Rectangle())
        .onTapGesture {
            if !isFocused.wrappedValue {
                isFocused.wrappedValue = true
            }
        }
        .animation(.easeOut(duration: 0.16), value: focused)
    }
}
