import QuickLook
import SwiftUI

struct ContentView: View {
    @Bindable var vm: StudioViewModel
    @FocusState private var urlFocused: Bool

    var body: some View {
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

                // Overlay estilo Quick Look com todas as capturas
                if vm.showCapturesOverlay {
                    CapturesOverlayView(vm: vm)
                        .transition(.opacity)
                        .zIndex(10)
                }
            }
            .animation(.easeOut(duration: 0.18), value: vm.showCapturesOverlay)
            .animation(.spring(response: 0.3, dampingFraction: 0.8), value: vm.isBusy || !vm.shots.isEmpty)
            .quickLookPreview($vm.quickLookURL)
            .sheet(isPresented: $vm.showAdvancedSheet) {
                AdvancedOptionsSheet(vm: vm)
            }
        }
        .toolbar {
            ToolbarItem(placement: .principal) {
                HStack(spacing: 8) {
                    Image(systemName: "globe")
                        .font(.system(size: 12.5))
                        .foregroundStyle(.secondary)

                    TextField("Digite um site ou localhost:3000", text: $vm.urlText)
                        .textFieldStyle(.plain)
                        .multilineTextAlignment(urlFocused ? .leading : .center)
                        .frame(minWidth: 300, idealWidth: 440, maxWidth: 540)
                        .focused($urlFocused)
                        .onSubmit {
                            vm.loadUrlInPreview()
                        }
                }
                .padding(.horizontal, 12)
            }

            ToolbarItem(placement: .primaryAction) {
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
        }
        .onChange(of: vm.focusUrlTrigger) { _, _ in
            urlFocused = true
        }
    }
}
